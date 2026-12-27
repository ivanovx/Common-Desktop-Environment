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
