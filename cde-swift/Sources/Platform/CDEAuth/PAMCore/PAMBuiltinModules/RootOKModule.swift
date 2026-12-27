import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

final class RootOKModule: PAMModule {
    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        switch operation {
        case .authenticate, .accountManagement, .preliminaryPasswordChange, .updatePassword:
            return getuid() == 0 ? .success : .authenticationError
        default: return .success
        }
    }
}
