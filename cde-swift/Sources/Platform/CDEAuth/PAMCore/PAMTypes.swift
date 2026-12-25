/// Статусите на Linux-PAM (същите числа, за да са взаимозаменяеми модулите).
public enum PAMStatus: Int32, Error, CaseIterable, Sendable {
    case success = 0, openError, symbolError, serviceError, systemError, bufferError
    case permissionDenied, authenticationError, credentialsInsufficient, authInfoUnavailable
    case userUnknown, maxTries, newAuthTokenRequired, accountExpired, sessionError
    case credentialsUnavailable, credentialsExpired, credentialsError, noModuleData
    case conversationError, authTokenError, authTokenRecoveryError, authTokenLockBusy
    case authTokenAgingDisabled, tryAgain, ignore, abort, authTokenExpired
    case moduleUnknown, badItem, conversationAgain, incomplete

    public var message: String {
        switch self {
        case .success: "Success"
        case .openError: "Failed to load module"
        case .symbolError: "Symbol not found"
        case .serviceError: "Error in service module"
        case .systemError: "System error"
        case .bufferError: "Memory buffer error"
        case .permissionDenied: "Permission denied"
        case .authenticationError: "Authentication failure"
        case .credentialsInsufficient: "Insufficient credentials to access authentication data"
        case .authInfoUnavailable: "Authentication service cannot retrieve authentication info"
        case .userUnknown: "User not known to the underlying authentication module"
        case .maxTries: "Have exhausted maximum number of retries for service"
        case .newAuthTokenRequired: "Authentication token is no longer valid; new one required"
        case .accountExpired: "User account has expired"
        case .sessionError: "Cannot make/remove an entry for the specified session"
        case .credentialsUnavailable: "Authentication service cannot retrieve user credentials"
        case .credentialsExpired: "User credentials expired"
        case .credentialsError: "Failure setting user credentials"
        case .noModuleData: "No module specific data is present"
        case .conversationError: "Conversation error"
        case .authTokenError: "Authentication token manipulation error"
        case .authTokenRecoveryError: "Authentication information cannot be recovered"
        case .authTokenLockBusy: "Authentication token lock busy"
        case .authTokenAgingDisabled: "Authentication token aging disabled"
        case .tryAgain: "Failed preliminary check by password service"
        case .ignore: "The return value should be ignored by PAM dispatch"
        case .abort: "Critical error - immediate abort"
        case .authTokenExpired: "Authentication token expired"
        case .moduleUnknown: "Module is unknown"
        case .badItem: "Bad item passed to pam_*_item()"
        case .conversationAgain: "Conversation is waiting for event"
        case .incomplete: "Application needs to call libpam again"
        }
    }

    /// Името в квадратните скоби на конфигурацията.
    static let configurationNames: [String: PAMStatus] = [
        "success": .success, "open_err": .openError, "symbol_err": .symbolError,
        "service_err": .serviceError, "system_err": .systemError, "buf_err": .bufferError,
        "perm_denied": .permissionDenied, "auth_err": .authenticationError,
        "cred_insufficient": .credentialsInsufficient, "authinfo_unavail": .authInfoUnavailable,
        "user_unknown": .userUnknown, "maxtries": .maxTries,
        "new_authtok_reqd": .newAuthTokenRequired, "acct_expired": .accountExpired,
        "session_err": .sessionError, "cred_unavail": .credentialsUnavailable,
        "cred_expired": .credentialsExpired, "cred_err": .credentialsError,
        "no_module_data": .noModuleData, "conv_err": .conversationError,
        "authtok_err": .authTokenError, "authtok_recover_err": .authTokenRecoveryError,
        "authtok_recovery_err": .authTokenRecoveryError, "authtok_lock_busy": .authTokenLockBusy,
        "authtok_disable_aging": .authTokenAgingDisabled, "try_again": .tryAgain,
        "ignore": .ignore, "abort": .abort, "authtok_expired": .authTokenExpired,
        "module_unknown": .moduleUnknown, "bad_item": .badItem,
        "conv_again": .conversationAgain, "incomplete": .incomplete,
    ]
}

/// Текстовите елементи. Разговорът, fail_delay и xauthdata не са текст и имат
/// отделни методи.
public enum PAMItem: Int32, CaseIterable, Sendable {
    case service = 1, user = 2, tty = 3, remoteHost = 4
    case authToken = 6, oldAuthToken = 7, remoteUser = 8, userPrompt = 9
    case xDisplay = 11, authTokenType = 13

    var isSecret: Bool { self == .authToken || self == .oldAuthToken }
}

public enum PAMFlags {
    public static let silent: Int32 = 0x8000
    public static let disallowNullAuthToken: Int32 = 0x1
    public static let establishCredentials: Int32 = 0x2
    public static let deleteCredentials: Int32 = 0x4
    public static let reinitializeCredentials: Int32 = 0x8
    public static let refreshCredentials: Int32 = 0x10
    public static let changeExpiredAuthToken: Int32 = 0x20
    public static let preliminaryPasswordCheck: Int32 = 0x4000
    public static let updateAuthToken: Int32 = 0x2000
    public static let dataReplace: Int32 = 0x2000_0000
}

public enum PAMMessageStyle: Int32, Sendable {
    case promptEchoOff = 1, promptEchoOn = 2, error = 3, information = 4
}

public struct PAMMessage: Equatable, Sendable {
    /// Суровото число: модулите на Linux-PAM имат и стилове извън четирите основни.
    public let style: Int32
    public let text: String
    public init(style: PAMMessageStyle, text: String) { self.init(style: style.rawValue, text: text) }
    public init(style: Int32, text: String) { self.style = style; self.text = text }
}

public struct PAMResponse: Equatable, Sendable {
    public let text: String?
    public init(text: String? = nil) { self.text = text }
}

/// Отговорите са по един на съобщение; nil прекъсва разговора.
public typealias PAMConversation = ([PAMMessage]) -> [PAMResponse]?

public enum PAMModuleType: String, CaseIterable, Sendable {
    case auth, account, password, session
}

public enum PAMControlAction: Equatable, Sendable {
    case ok, done, bad, die, ignore, reset, jump(Int)
}

public struct PAMControl: Equatable, Sendable {
    public var actions: [PAMStatus: PAMControlAction]
    public var fallback: PAMControlAction

    public init(_ actions: [PAMStatus: PAMControlAction], default fallback: PAMControlAction) {
        self.actions = actions
        self.fallback = fallback
    }

    public func action(for status: PAMStatus) -> PAMControlAction { actions[status] ?? fallback }

    public static let required = PAMControl(
        [.success: .ok, .newAuthTokenRequired: .ok, .ignore: .ignore], default: .bad)
    public static let requisite = PAMControl(
        [.success: .ok, .newAuthTokenRequired: .ok, .ignore: .ignore], default: .die)
    public static let sufficient = PAMControl(
        [.success: .done, .newAuthTokenRequired: .done], default: .ignore)
    public static let optional = PAMControl(
        [.success: .ok, .newAuthTokenRequired: .ok], default: .ignore)
}

public enum PAMOperation: Sendable {
    case authenticate, setCredentials, accountManagement, openSession, closeSession
    case preliminaryPasswordChange, updatePassword

    public var moduleType: PAMModuleType {
        switch self {
        case .authenticate, .setCredentials: .auth
        case .accountManagement: .account
        case .openSession, .closeSession: .session
        case .preliminaryPasswordChange, .updatePassword: .password
        }
    }

    /// Втората фаза минава през стека по пътя, записан от първата.
    enum Chain { case own, records, follows, mustFollow }
    var chain: Chain {
        switch self {
        case .authenticate, .openSession, .preliminaryPasswordChange: .records
        case .setCredentials, .closeSession: .follows
        case .updatePassword: .mustFollow
        case .accountManagement: .own
        }
    }

    var logName: String {
        switch self {
        case .setCredentials: "setcred"
        case .updatePassword, .preliminaryPasswordChange: "chauthtok"
        case .authenticate, .accountManagement, .openSession, .closeSession: moduleType.rawValue
        }
    }
}

public struct PAMConfigEntry: Equatable, Sendable {
    public var type: PAMModuleType
    public var control: PAMControl
    public var modulePath: String
    public var arguments: [String]
    /// Нивото на substack: скоковете и die/done важат само вътре в него.
    public var level: Int
    /// "-" пред вида: липсващ модул не се отбелязва в системния журнал.
    public var quiet: Bool

    public init(type: PAMModuleType, control: PAMControl, modulePath: String,
                arguments: [String] = [], level: Int = 0, quiet: Bool = false) {
        self.type = type; self.control = control; self.modulePath = modulePath
        self.arguments = arguments; self.level = level; self.quiet = quiet
    }
}

public struct PAMConfigurationError: Error, Equatable, CustomStringConvertible {
    public let file: String
    public let line: Int
    public let reason: String
    public var description: String { "\(file):\(line): \(reason)" }
}

public protocol PAMModule: AnyObject {
    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus
}

public protocol PAMModuleResolving {
    func module(for entry: PAMConfigEntry) throws -> PAMModule
}

public struct StaticPAMModuleResolver: PAMModuleResolving {
    private let modules: [String: PAMModule]
    public init(modules: [String: PAMModule]) { self.modules = modules }
    public func module(for entry: PAMConfigEntry) throws -> PAMModule {
        guard let module = modules[entry.modulePath] else { throw PAMStatus.moduleUnknown }
        return module
    }
}
