import PAMCore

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
