import DtSvcCore
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum EndRequest: Sendable {
    /// Asks the process to end; it can save its work.
    case end
    /// The kernel removes it at once.
    case force

    var signal: Int32 { self == .end ? SIGTERM : SIGKILL }
    var signalName: String { self == .end ? "TERM" : "KILL" }
}
