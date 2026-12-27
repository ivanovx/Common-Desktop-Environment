import Foundation

/// Swift implementation of the Motif Workspace Manager (WSM) selection wire
/// protocol from clients/mwm/WmWsmLib. Integers use the protocol's network byte
/// order; lists use CARD16 counts; request/reply target names are defined below.
public enum WSMProtocol {
    public static let format: Int32 = 8
    public static let windowMask: UInt32 = 0x1FFF_FFFF
    /// `WmWsmLib` reserves the upper three XID bits to mark icon-window data;
    /// `_WSMGetConfigFormatType` treats any bit outside `windowMask` as icon.
    public static let iconWindowTag: UInt32 = 0x2000_0000

    /// Numeric values from `WSMErrorCode` in `WmWsmLib/wsm_proto.h`.
    public enum ErrorCode: Int, Equatable, Sendable {
        case success = 0
        case internalError = 1
        case conversionFailed = 2
        case noSelectionOwner = 3
        case timeout = 4
        case noConfigFormat = 5
        case configFormatAlreadySet = 6
    }
    public static let targetNames = [
        "_MOTIF_WSM_CONNECT",
        "_MOTIF_WM_EXTENSIONS",
        "_MOTIF_WM_CONFIG_FORMAT",
        "_MOTIF_WSM_GET_STATE",
        "_MOTIF_WSM_SET_STATE",
        "_MOTIF_WSM_REGISTER_WINDOW",
        "_MOTIF_WSM_WM_GET_BACKGROUND_WINDOW",
        "_MOTIF_WSM_WM_SET_BACKGROUND_WINDOW",
        "_MOTIF_WSM_WM_WINDOWS",
        "_MOTIF_WSM_WM_FOCUS",
        "_MOTIF_WSM_WM_POINTER",
    ]

    public static func selectionName(screen: Int, client: ClientType) throws -> String {
        guard (0...Int(UInt16.max)).contains(screen) else { throw CodecError.invalidScreen(screen) }
        return "\(client == .windowManager ? "WM" : "WSM")_S\(screen)"
    }

    public enum ClientType: Hashable, Sendable {
        case workspaceManager
        case windowManager
    }

    public enum MessageType: UInt8, CaseIterable, Sendable {
        case connect = 0
        case extensions = 1
        case configFormat = 2
        case getState = 3
        case setState = 4
        case registerWindow = 5
        case getBackgroundWindow = 6
        case setBackgroundWindow = 7
        case windows = 8
        case focus = 9
        case pointer = 10

        public var targetName: String { WSMProtocol.targetNames[Int(rawValue)] }
    }

    public enum Format: Int, Sendable {
        case global = 0
        case window = 1
        case icon = 2
    }

    public struct Attribute: Equatable, Sendable {
        public let name: String
        public let size: UInt8
        public let isList: Bool

        public init(name: String, size: UInt8, isList: Bool) {
            self.name = name
            self.size = size
            self.isList = isList
        }
    }

    public struct ConfigFormats: Equatable, Sendable {
        public var acceptsDiffs: Bool
        public var global: [Attribute]
        public var window: [Attribute]
        public var icon: [Attribute]

        public init(acceptsDiffs: Bool = false, global: [Attribute] = [],
                    window: [Attribute] = [], icon: [Attribute] = []) {
            self.acceptsDiffs = acceptsDiffs
            self.global = global
            self.window = window
            self.icon = icon
        }

        public subscript(_ format: Format) -> [Attribute] {
            get {
                switch format {
                case .global: return global
                case .window: return window
                case .icon: return icon
                }
            }
            set {
                switch format {
                case .global: global = newValue
                case .window: window = newValue
                case .icon: icon = newValue
                }
            }
        }

        public func format(for window: UInt32) -> Format {
            if window == 0 { return .global }
            return window & ~WSMProtocol.windowMask == 0 ? .window : .icon
        }
    }

    public enum Value: Equatable, Sendable {
        case scalar(UInt32)
        case chars([UInt8])
        case shorts([UInt16])
        case longs([UInt32])
    }

    public struct WindowData: Equatable, Sendable {
        public let name: String
        public let value: Value

        public init(name: String, value: Value) {
            self.name = name
            self.value = value
        }
    }

    public struct WindowInfo: Equatable, Sendable {
        public let window: UInt32
        public let data: [WindowData]

        public init(window: UInt32, data: [WindowData]) {
            self.window = window
            self.data = data
        }
    }

    public struct AttributePair: Equatable, Sendable {
        public let allowed: [UInt32]
        public let prohibited: [UInt32]

        public init(allowed: [UInt32], prohibited: [UInt32]) {
            self.allowed = allowed
            self.prohibited = prohibited
        }
    }

    public struct WindowEntry: Equatable, Sendable {
        public let windows: [UInt32]
        public let matchProperties: [UInt32]

        public init(windows: [UInt32], matchProperties: [UInt32]) {
            self.windows = windows
            self.matchProperties = matchProperties
        }
    }

    public enum Request: Equatable, Sendable {
        case connect(versions: [UInt8])
        case extensions([String])
        case configFormat
        case getState(window: UInt32, diffsAllowed: Bool)
        case setState([WindowInfo])
        case registerWindow(UInt32)
        case getBackgroundWindow(screen: UInt16)
        case setBackgroundWindow(UInt32)
        case windows(locationFlags: UInt32, properties: [UInt32], matches: [AttributePair])
        case focus
        case pointer

        public var type: MessageType {
            switch self {
            case .connect: return .connect
            case .extensions: return .extensions
            case .configFormat: return .configFormat
            case .getState: return .getState
            case .setState: return .setState
            case .registerWindow: return .registerWindow
            case .getBackgroundWindow: return .getBackgroundWindow
            case .setBackgroundWindow: return .setBackgroundWindow
            case .windows: return .windows
            case .focus: return .focus
            case .pointer: return .pointer
            }
        }
    }

    public enum Reply: Equatable, Sendable {
        case connect(version: UInt8)
        case extensions([String])
        case configFormat(ConfigFormats)
        case getState([WindowInfo])
        case setState
        case registerWindow([WindowData])
        case getBackgroundWindow(UInt32)
        case setBackgroundWindow(UInt32)
        case windows([WindowEntry])
        case focus(UInt32)
        case pointer(window: UInt32, locationFlags: UInt32)

        public var type: MessageType {
            switch self {
            case .connect: return .connect
            case .extensions: return .extensions
            case .configFormat: return .configFormat
            case .getState: return .getState
            case .setState: return .setState
            case .registerWindow: return .registerWindow
            case .getBackgroundWindow: return .getBackgroundWindow
            case .setBackgroundWindow: return .setBackgroundWindow
            case .windows: return .windows
            case .focus: return .focus
            case .pointer: return .pointer
            }
        }
    }

    public enum CodecError: Error, LocalizedError, Equatable {
        case unsupportedType
        case mismatchedType
        case truncated(offset: Int, needed: Int)
        case trailingBytes(Int)
        case countOutOfRange(Int)
        case invalidAttribute(String)
        case invalidValue(String)
        case missingConfigFormat
        case configFormatAlreadySet
        case invalidScreen(Int)

        public var legacyErrorCode: ErrorCode {
            switch self {
            case .missingConfigFormat: return .noConfigFormat
            case .configFormatAlreadySet: return .configFormatAlreadySet
            case .truncated(_, _), .trailingBytes(_), .invalidAttribute(_), .invalidValue(_),
                 .countOutOfRange(_), .unsupportedType, .mismatchedType, .invalidScreen(_):
                return .conversionFailed
            }
        }

        public var errorDescription: String? {
            switch self {
            case .unsupportedType: return "unsupported WSM message type"
            case .mismatchedType: return "WSM reply/request type mismatch"
            case .truncated(let offset, let needed): return "truncated WSM message at byte \(offset), need \(needed) more"
            case .trailingBytes(let count): return "WSM message has \(count) trailing bytes"
            case .countOutOfRange(let count): return "WSM list count is out of CARD16 range: \(count)"
            case .invalidAttribute(let name): return "invalid WSM config attribute: \(name)"
            case .invalidValue(let name): return "WSM data does not match attribute \(name)"
            case .missingConfigFormat: return "WSM request requires config format negotiation first"
            case .configFormatAlreadySet: return "WSM connect/config-format is invalid after config negotiation"
            case .invalidScreen(let screen): return "invalid WSM screen number: \(screen)"
            }
        }
    }

    /// Stateful counterpart to the C library's per-screen format cache.
    /// `EXTENSIONS` starts a fresh negotiation; the `CONFIG_FORMAT` reply
    /// determines the packing tables used by subsequent state messages.
    public struct Session: Sendable {
        public internal(set) var formats = ConfigFormats()

        public init() {}

        public mutating func encode(_ request: Request) throws -> Data {
            let bytes = try WSMProtocol.encode(request, formats: formats)
            if case .extensions = request { formats = ConfigFormats() }
            return bytes
        }

        public mutating func decodeReply(_ data: Data, for request: Request) throws -> Reply {
            let reply = try WSMProtocol.decodeReply(data, for: request, formats: formats)
            accept(reply)
            return reply
        }

        public mutating func accept(_ reply: Reply) {
            if case .configFormat(let negotiated) = reply { formats = negotiated }
        }
    }
}
