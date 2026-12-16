import Foundation

public enum PAMStatus: Int32, Error, CaseIterable, Sendable {
    case success = 0, openError = 1, symbolError = 2, serviceError = 3
    case systemError = 4, bufferError = 5, conversationError = 6, permissionDenied = 7
    case maxTries = 8, authenticationError = 9, newAuthTokenRequired = 10
    case credentialsInsufficient = 11, authInfoUnavailable = 12, userUnknown = 13
    case credentialsUnavailable = 14, credentialsExpired = 15, credentialsError = 16
    case accountExpired = 17, authTokenExpired = 18, sessionError = 19
    case authTokenError = 20, authTokenRecoveryError = 21, authTokenLockBusy = 22
    case authTokenAgingDisabled = 23, noModuleData = 24, ignore = 25
    case abort = 26, tryAgain = 27

    public var message: String {
        switch self {
        case .success: "Success"
        case .openError: "Dlopen failure"
        case .symbolError: "Symbol not found"
        case .serviceError: "Error in underlying service module"
        case .systemError: "System error"
        case .bufferError: "Memory buffer error"
        case .conversationError: "Conversation failure"
        case .permissionDenied: "Permission denied"
        case .maxTries: "Maximum number of attempts exceeded"
        case .authenticationError: "Authentication failed"
        case .newAuthTokenRequired: "Get new authentication token"
        case .credentialsInsufficient: "Insufficient credentials"
        case .authInfoUnavailable: "Cannot retrieve authentication information"
        case .userUnknown: "No account present for user"
        case .credentialsUnavailable: "Cannot retrieve user credentials"
        case .credentialsExpired: "User credentials have expired"
        case .credentialsError: "Failure setting user credentials"
        case .accountExpired: "User account has expired"
        case .authTokenExpired: "User password has expired"
        case .sessionError: "Cannot make or remove session entry"
        case .authTokenError: "Authentication token manipulation error"
        case .authTokenRecoveryError: "Authentication token cannot be recovered"
        case .authTokenLockBusy: "Authentication token lock busy"
        case .authTokenAgingDisabled: "Authentication token aging disabled"
        case .noModuleData: "Module-specific data not found"
        case .ignore: "Ignore module"
        case .abort: "General PAM failure"
        case .tryAgain: "Password update failed; try again"
        }
    }
}

public enum PAMItem: Int32, CaseIterable, Sendable {
    case service = 1, user = 2, tty = 3, remoteHost = 4, conversation = 5
    case authToken = 6, oldAuthToken = 7, remoteUser = 8, userPrompt = 9
}

public enum PAMFlags {
    public static let silent = Int32(bitPattern: 0x8000_0000)
    public static let disallowNullAuthToken: Int32 = 2
    public static let establishCredentials: Int32 = 1
    public static let deleteCredentials: Int32 = 2
    public static let reinitializeCredentials: Int32 = 4
    public static let refreshCredentials: Int32 = 8
    public static let changeExpiredAuthToken: Int32 = 4
    public static let preliminaryPasswordCheck: Int32 = 1
    public static let updateAuthToken: Int32 = 2
}

public enum PAMMessageStyle: Int32, Sendable { case promptEchoOff = 1, promptEchoOn = 2, error = 3, information = 4 }
public struct PAMMessage: Equatable, Sendable {
    public let style: PAMMessageStyle
    public let text: String
    public init(style: PAMMessageStyle, text: String) { self.style = style; self.text = text }
}
public struct PAMResponse: Equatable, Sendable {
    public let text: String?
    public let status: Int32
    public init(text: String? = nil, status: Int32 = 0) { self.text = text; self.status = status }
}
public typealias PAMConversation = ([PAMMessage]) -> [PAMResponse]?

public enum PAMModuleType: String, CaseIterable, Sendable {
    case auth, account, password, session
}

public enum PAMControlAction: Equatable, Sendable {
    case ok, done, bad, die, ignore, reset, jump(Int)
}

public enum PAMControl: Equatable, Sendable {
    case required, sufficient, optional, requisite
    case extended([Int32: PAMControlAction], default: PAMControlAction)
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

    public var defaultFailure: PAMStatus {
        switch self {
        case .authenticate: .authenticationError
        case .setCredentials: .credentialsError
        case .accountManagement: .accountExpired
        case .openSession, .closeSession: .sessionError
        case .preliminaryPasswordChange, .updatePassword: .authTokenError
        }
    }
}

public struct PAMConfigEntry: Equatable, Sendable {
    public let service: String
    public let type: PAMModuleType
    public let control: PAMControl
    public let modulePath: String
    public let arguments: [String]
    public let line: Int

    public init(service: String, type: PAMModuleType, control: PAMControl,
                modulePath: String, arguments: [String] = [], line: Int = 0) {
        self.service = service; self.type = type; self.control = control
        self.modulePath = modulePath; self.arguments = arguments; self.line = line
    }
}

public struct PAMConfigurationError: Error, Equatable, CustomStringConvertible {
    public let line: Int
    public let reason: String
    public var description: String { "pam.conf:\(line): \(reason)" }
    public init(line: Int, reason: String) { self.line = line; self.reason = reason }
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
        guard let module = modules[entry.modulePath] else { throw PAMStatus.openError }
        return module
    }
}
