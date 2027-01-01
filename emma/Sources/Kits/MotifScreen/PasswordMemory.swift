import CLogin
import Foundation

/// For programs that passwords go through.
public enum PasswordMemory {
    /// No core file, and no access for the other processes of the user.
    public static func protect() {
        var none = rlimit(rlim_cur: 0, rlim_max: 0)
        #if os(Linux)
        setrlimit(__rlimit_resource_t(UInt32(4)), &none)   // RLIMIT_CORE
        #else
        setrlimit(RLIMIT_CORE, &none)
        #endif
        typealias Control = @convention(c) (Int32, UInt, UInt, UInt, UInt) -> Int32
        if let symbol = dlsym(nil, "prctl") {
            _ = unsafeBitCast(symbol, to: Control.self)(4, 0, 0, 0, 0)   // PR_SET_DUMPABLE
        }
        eds_deny_tracing()
    }
}
