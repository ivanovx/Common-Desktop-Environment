import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

final class PAMNativeModule: PAMModule {
    private typealias Function = @convention(c) (
        OpaquePointer, Int32, Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32

    let library: UnsafeMutableRawPointer

    init(library: UnsafeMutableRawPointer) { self.library = library }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        let symbol: String
        switch operation {
        case .authenticate: symbol = "pam_sm_authenticate"
        case .setCredentials: symbol = "pam_sm_setcred"
        case .accountManagement: symbol = "pam_sm_acct_mgmt"
        case .openSession: symbol = "pam_sm_open_session"
        case .closeSession: symbol = "pam_sm_close_session"
        case .preliminaryPasswordChange, .updatePassword: symbol = "pam_sm_chauthtok"
        }
        guard let address = dlsym(library, symbol) else {
            transaction.log(LOG_ERR, "module does not define \(symbol)")
            return .moduleUnknown
        }
        let buffers = arguments.map { PAMBuffer($0) }
        var argv: [UnsafeMutablePointer<CChar>?] = buffers.map(\.pointer) + [nil]
        let result = withExtendedLifetime(buffers) {
            unsafeBitCast(address, to: Function.self)(transaction.handle, flags, Int32(arguments.count), &argv)
        }
        return PAMStatus(rawValue: result) ?? .permissionDenied
    }
}
