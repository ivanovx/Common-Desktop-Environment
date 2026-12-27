import CDBus
import Foundation

/// One argument of a desktop message.
public struct BusArgument: Equatable, Sendable {
    public enum Mode: Int32, Sendable { case input = 0, output = 1, both = 2 }
    public var type: String
    public var mode: Mode
    public var bytes: [UInt8]

    public init(type: String, mode: Mode = .input, bytes: [UInt8] = []) {
        self.type = type
        self.mode = mode
        self.bytes = bytes
    }

    public init(type: String, mode: Mode = .input, text: String) {
        self.init(type: type, mode: mode, bytes: Array(text.utf8))
    }

    public var text: String { String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
}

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
