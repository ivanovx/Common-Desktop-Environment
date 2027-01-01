import CPAM

final class ConstantModule: PAMModule {
    let status: PAMStatus
    init(_ status: PAMStatus) { self.status = status }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        if status == .success { return .success }
        switch operation {
        case .authenticate: return .authenticationError
        case .setCredentials: return .credentialsError
        case .accountManagement: return .accountExpired
        case .openSession, .closeSession: return .sessionError
        case .preliminaryPasswordChange, .updatePassword: return .authTokenError
        }
    }
}
