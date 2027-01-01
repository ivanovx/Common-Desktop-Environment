#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import PAMCore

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
