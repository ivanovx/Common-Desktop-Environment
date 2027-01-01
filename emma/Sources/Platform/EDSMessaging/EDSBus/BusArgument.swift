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
