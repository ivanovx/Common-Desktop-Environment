// Входът през PAM (libs/pam-swift). Заменя pam_svc.c.
//
// Една транзакция живее от името на потребителя до края на сесията:
//   authenticate -> acct_mgmt (и смяна на изтекла парола) -> setcred ->
//   open_session -> ... -> close_session -> setcred(DELETE) -> end
// Въпросите и съобщенията на модулите отиват направо на екрана за вход. В C
// паролата се искаше предварително и всеки друг въпрос получаваше нея за отговор.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import PAMCore

/// Екранът за вход, както го вижда проверката.
public protocol LoginPrompter: AnyObject {
    /// nil: потребителят се е отказал или екранът го няма.
    func ask(_ prompt: String, echo: Bool) -> String?
    func show(_ message: String)
}

public protocol LoginSession: AnyObject {
    /// Името може да е променено от PAM модул.
    var userName: String { get }
    /// Подготвя сесията (като root). Връща средата за нея или nil при отказ.
    func open(identity: ProcessIdentity, environment: [String]) -> [String]?
    func close()
}

public enum LoginAttempt {
    case success(LoginSession)
    case failure(String)
    /// Отказ от страна на потребителя: започва се отначало без съобщение.
    case cancelled
}

public protocol LoginAuthenticator {
    func login(display: ManagedDisplay, name: String, prompter: LoginPrompter) -> LoginAttempt
}

private let incorrectLogin = "Login incorrect; please try again."

/// Групите са в процеса на дисплея, преди setcred, за да може модул (pam_group) да
/// добави свои; процесът на сесията ги наследява.
private func setGroups(_ identity: ProcessIdentity, logger: Logger) -> Bool {
    guard geteuid() == 0, initgroups(identity.user, identity.gid) != 0 else { return true }
    logger.error("initgroups(\(identity.user)) failed: \(String(cString: strerror(errno)))\n")
    return false
}

public struct PamLoginAuthenticator: LoginAuthenticator {
    public var service: String
    public var loader: PAMConfigurationLoader
    private let logger: Logger

    public init(service: String, loader: PAMConfigurationLoader = .system(), logger: Logger = .shared) {
        self.service = service
        self.loader = loader
        self.logger = logger
    }

    /// PAM_RHOST: хостът от "хост:0" за отдалечени дисплеи.
    static func remoteHost(_ d: ManagedDisplay) -> String? {
        guard d.displayType.location != .local, let colon = d.name.lastIndex(of: ":"),
              colon != d.name.startIndex else { return nil }
        return String(d.name[..<colon])
    }

    public func login(display d: ManagedDisplay, name: String, prompter: LoginPrompter) -> LoginAttempt {
        var cancelled = false
        var lastError: String?
        let conversation: PAMConversation = { [weak prompter] messages in
            guard let prompter else { return nil }
            var replies: [PAMResponse] = []
            for message in messages {
                switch PAMMessageStyle(rawValue: message.style) {
                case .promptEchoOff, .promptEchoOn:
                    let echo = message.style == PAMMessageStyle.promptEchoOn.rawValue
                    guard let answer = prompter.ask(message.text, echo: echo) else {
                        cancelled = true
                        return nil
                    }
                    replies.append(PAMResponse(text: answer))
                case .error, .information:
                    if message.style == PAMMessageStyle.error.rawValue { lastError = message.text }
                    prompter.show(message.text)
                    replies.append(PAMResponse())
                case nil:
                    return nil
                }
            }
            return replies
        }

        let pam: PAMTransaction
        do {
            pam = try PAMTransaction(service: service, user: name, loader: loader, conversation: conversation)
        } catch {
            logger.error("PAM service \(service) cannot be used: \(error)\n")
            return .failure("Login is not configured (PAM service \"\(service)\").")
        }
        func fail(_ status: PAMStatus, _ text: String) -> LoginAttempt {
            logger.debug("PAM refused the login: \(status)\n")
            pam.end(status: status)
            return cancelled ? .cancelled : .failure(lastError ?? text)
        }

        _ = pam.set(.tty, d.name)
        _ = pam.set(.xDisplay, d.name)
        _ = pam.set(.remoteHost, Self.remoteHost(d))
        if let auth = d.authorizations.first(where: { $0.name == AuthProtocolEntry.mitMagicCookieName }) {
            pam.setXAuthority(name: String(decoding: auth.name, as: UTF8.self), data: auth.data)
        }

        var status = pam.authenticate()
        switch status {
        case .success: break
        case .maxTries: return fail(status, "Too many login attempts.")
        // Непознатото име и грешната парола не се различават за потребителя.
        case .authenticationError, .userUnknown: return fail(status, incorrectLogin)
        default:
            if !cancelled { logger.error("PAM authentication on display \(d.name): \(status)\n") }
            return fail(status, incorrectLogin)
        }

        status = pam.accountManagement()
        if status == .newAuthTokenRequired {
            prompter.show("Your password has expired. Please choose a new one.")
            lastError = nil
            status = pam.changeAuthToken(flags: PAMFlags.changeExpiredAuthToken)
            guard status == .success else { return fail(status, "The password was not changed.") }
        }
        guard status == .success else {
            return fail(status, status == .accountExpired
                ? "Your account has expired; please see your system administrator."
                : "You are not allowed to log in now.")
        }
        guard let user = pam.string(.user), !user.isEmpty else { return fail(.userUnknown, incorrectLogin) }
        return .success(PamSession(pam: pam, userName: user, logger: logger))
    }
}

final class PamSession: LoginSession {
    private let pam: PAMTransaction
    private let logger: Logger
    let userName: String
    private var isOpen = false

    init(pam: PAMTransaction, userName: String, logger: Logger) {
        self.pam = pam; self.userName = userName; self.logger = logger
        // Нататък никой не чака въпроси; съобщенията отиват в журнала.
        pam.setConversation { messages in
            messages.map { message in
                logger.info("PAM: \(message.text)\n")
                return PAMResponse()
            }
        }
    }

    func open(identity: ProcessIdentity, environment: [String]) -> [String]? {
        for entry in environment { _ = pam.putEnvironment(entry) }
        guard setGroups(identity, logger: logger) else { return nil }
        var status = pam.setCredentials()
        if status == .success {
            status = pam.openSession()
            if status == .success {
                isOpen = true
                return pam.environmentList
            }
            _ = pam.setCredentials(flags: PAMFlags.deleteCredentials)
        }
        logger.error("Opening the PAM session of \(userName): \(status)\n")
        return nil
    }

    func close() {
        guard !pam.isEnded else { return }
        var status = PAMStatus.success
        if isOpen {
            isOpen = false
            status = pam.closeSession()
            if status != .success { logger.error("Closing the PAM session of \(userName): \(status)\n") }
            _ = pam.setCredentials(flags: PAMFlags.deleteCredentials)
        }
        pam.end(status: status)
    }
}

/// Проверка без PAM, ако ресурсът pamService е празен.
public struct ShadowLoginAuthenticator: LoginAuthenticator {
    private let authenticator: Authenticator
    private let logger: Logger

    public init(authenticator: Authenticator, logger: Logger = .shared) {
        self.authenticator = authenticator
        self.logger = logger
    }

    public func login(display d: ManagedDisplay, name: String, prompter: LoginPrompter) -> LoginAttempt {
        guard let password = prompter.ask("Password:", echo: false) else { return .cancelled }
        switch authenticator.authenticate(display: d, name: name, password: password) {
        case .ok: return .success(PlainSession(userName: name, logger: logger))
        case .home: return .failure("Unable to change to home directory.")
        case .badUID: return .failure("Invalid user ID.")
        case .badGID: return .failure("Invalid group ID.")
        default: return .failure(incorrectLogin)
        }
    }
}

final class PlainSession: LoginSession {
    let userName: String
    private let logger: Logger
    init(userName: String, logger: Logger) { self.userName = userName; self.logger = logger }
    func open(identity: ProcessIdentity, environment: [String]) -> [String]? {
        setGroups(identity, logger: logger) ? environment : nil
    }
    func close() {}
}
