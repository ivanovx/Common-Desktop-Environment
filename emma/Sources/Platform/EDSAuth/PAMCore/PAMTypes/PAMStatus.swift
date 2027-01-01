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
