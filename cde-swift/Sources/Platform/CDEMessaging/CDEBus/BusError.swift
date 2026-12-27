import CDBus
import Foundation

public enum BusError: Error, Equatable, CustomStringConvertible {
    /// No session bus (DBUS_SESSION_BUS_ADDRESS unset, daemon gone).
    case unavailable(String)
    /// Nobody handles the operation and nothing could be started for it.
    case noHandler(String)
    /// The handler could not do it.
    case failed(String)
    /// The user stopped it; there is nothing to report.
    case canceled

    public var description: String {
        switch self {
        case .unavailable(let why): "The desktop message bus is not available: \(why)"
        case .noHandler(let op): "No program handles \(op)."
        case .failed(let why): why
        case .canceled: "Canceled."
        }
    }
}
