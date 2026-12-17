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

    public static func encode(_ request: Request, formats: ConfigFormats = .init()) throws -> Data {
        try validateNegotiation(type: request.type, formats: formats)
        var writer = Writer()
        switch request {
        case .connect(let versions):
            try writer.count(versions.count)
            for value in versions { writer.u8(value) }
        case .extensions(let names):
            try writer.count(names.count)
            for name in names { try writer.string(name) }
        case .configFormat, .focus, .pointer:
            break
        case .getState(let window, let diffsAllowed):
            writer.u32(window); writer.bool(diffsAllowed)
        case .setState(let windows):
            try writer.count(windows.count)
            for window in windows { try encode(window, into: &writer, formats: formats) }
        case .registerWindow(let window):
            writer.u32(window)
        case .getBackgroundWindow(let screen):
            writer.u16(screen)
        case .setBackgroundWindow(let window):
            writer.u32(window)
        case .windows(let flags, let properties, let matches):
            writer.u32(flags)
            try writer.count(properties.count)
            for property in properties { writer.u32(property) }
            try writer.count(matches.count)
            for pair in matches {
                guard pair.allowed.count == pair.prohibited.count else {
                    throw CodecError.invalidValue("attribute pair lengths")
                }
                try writer.count(pair.allowed.count)
                for value in pair.allowed { writer.u32(value) }
                for value in pair.prohibited { writer.u32(value) }
            }
        }
        return writer.data
    }

    public static func decodeRequest(_ data: Data, type: MessageType,
                                     formats: ConfigFormats = .init()) throws -> Request {
        try validateNegotiation(type: type, formats: formats)
        var reader = Reader(data)
        let result: Request
        switch type {
        case .connect:
            let count = try reader.count()
            result = .connect(versions: try (0..<count).map { _ in try reader.u8() })
        case .extensions:
            let count = try reader.count()
            result = .extensions(try (0..<count).map { _ in try reader.string() })
        case .configFormat: result = .configFormat
        case .getState: result = .getState(window: try reader.u32(), diffsAllowed: try reader.bool())
        case .setState:
            let count = try reader.count()
            result = .setState(try (0..<count).map { _ in try decodeWindowInfo(from: &reader, formats: formats) })
        case .registerWindow:
            result = .registerWindow(try reader.u32())
        case .getBackgroundWindow: result = .getBackgroundWindow(screen: try reader.u16())
        case .setBackgroundWindow: result = .setBackgroundWindow(try reader.u32())
        case .windows:
            let flags = try reader.u32()
            let propertyCount = try reader.count()
            let properties = try (0..<propertyCount).map { _ in try reader.u32() }
            let matchCount = try reader.count()
            let matches = try (0..<matchCount).map { _ -> AttributePair in
                let count = try reader.count()
                let allowed = try (0..<count).map { _ in try reader.u32() }
                let prohibited = try (0..<count).map { _ in try reader.u32() }
                return AttributePair(allowed: allowed, prohibited: prohibited)
            }
            result = .windows(locationFlags: flags, properties: properties, matches: matches)
        case .focus: result = .focus
        case .pointer: result = .pointer
        }
        try reader.finish()
        return result
    }

    public static func encode(_ reply: Reply, for request: Request,
                              formats: ConfigFormats = .init()) throws -> Data {
        guard reply.type == request.type else { throw CodecError.mismatchedType }
        var writer = Writer()
        switch reply {
        case .connect(let version): writer.u8(version)
        case .extensions(let names):
            try writer.count(names.count)
            for name in names { try writer.string(name) }
        case .configFormat(let config):
            writer.bool(config.acceptsDiffs)
            try encode(config.global, into: &writer)
            try encode(config.window, into: &writer)
            try encode(config.icon, into: &writer)
        case .getState(let windows):
            try writer.count(windows.count)
            for window in windows { try encode(window, into: &writer, formats: formats) }
        case .setState: break
        case .registerWindow(let data):
            guard case .registerWindow = request else { throw CodecError.mismatchedType }
            try encode(data: data, using: .window, into: &writer, formats: formats)
        case .getBackgroundWindow(let window), .setBackgroundWindow(let window), .focus(let window):
            writer.u32(window)
        case .windows(let entries):
            try writer.count(entries.count)
            for entry in entries {
                try writer.count(entry.windows.count)
                for window in entry.windows { writer.u32(window) }
                try writer.count(entry.matchProperties.count)
                for property in entry.matchProperties { writer.u32(property) }
            }
        case .pointer(let window, let locationFlags):
            writer.u32(window); writer.u32(locationFlags)
        }
        return writer.data
    }

    public static func decodeReply(_ data: Data, for request: Request,
                                   formats: ConfigFormats = .init()) throws -> Reply {
        var reader = Reader(data)
        let result: Reply
        switch request.type {
        case .connect: result = .connect(version: try reader.u8())
        case .extensions:
            let count = try reader.count()
            result = .extensions(try (0..<count).map { _ in try reader.string() })
        case .configFormat:
            var config = ConfigFormats(acceptsDiffs: try reader.bool())
            config.global = try decodeAttributes(from: &reader)
            config.window = try decodeAttributes(from: &reader)
            config.icon = try decodeAttributes(from: &reader)
            result = .configFormat(config)
        case .getState:
            let count = try reader.count()
            result = .getState(try (0..<count).map { _ in try decodeWindowInfo(from: &reader, formats: formats) })
        case .setState: result = .setState
        case .registerWindow:
            guard case .registerWindow = request else { throw CodecError.mismatchedType }
            result = .registerWindow(try decodeData(from: &reader, using: .window, formats: formats))
        case .getBackgroundWindow: result = .getBackgroundWindow(try reader.u32())
        case .setBackgroundWindow: result = .setBackgroundWindow(try reader.u32())
        case .windows:
            let count = try reader.count()
            let entries = try (0..<count).map { _ -> WindowEntry in
                let windowCount = try reader.count()
                let windows = try (0..<windowCount).map { _ in try reader.u32() }
                let propertyCount = try reader.count()
                let properties = try (0..<propertyCount).map { _ in try reader.u32() }
                return WindowEntry(windows: windows, matchProperties: properties)
            }
            result = .windows(entries)
        case .focus: result = .focus(try reader.u32())
        case .pointer: result = .pointer(window: try reader.u32(), locationFlags: try reader.u32())
        }
        try reader.finish()
        return result
    }

    private static func validateNegotiation(type: MessageType, formats: ConfigFormats) throws {
        let requiresFormat = type == .getState || type == .setState || type == .registerWindow
        if requiresFormat && formats.global.isEmpty && formats.window.isEmpty && formats.icon.isEmpty {
            throw CodecError.missingConfigFormat
        }
        if (type == .connect || type == .configFormat)
            && (!formats.global.isEmpty || !formats.window.isEmpty || !formats.icon.isEmpty) {
            throw CodecError.configFormatAlreadySet
        }
    }

    private static func encode(_ attrs: [Attribute], into writer: inout Writer) throws {
        try writer.count(attrs.count)
        for attr in attrs {
            try writer.string(attr.name)
            writer.u8(attr.size)
            writer.bool(attr.isList)
        }
    }

    private static func decodeAttributes(from reader: inout Reader) throws -> [Attribute] {
        let count = try reader.count()
        return try (0..<count).map { _ in
            Attribute(name: try reader.string(), size: try reader.u8(), isList: try reader.bool())
        }
    }

    private static func encode(_ info: WindowInfo, into writer: inout Writer,
                               formats: ConfigFormats) throws {
        writer.u32(info.window)
        try encode(data: info.data, for: info.window, into: &writer, formats: formats)
    }

    private static func decodeWindowInfo(from reader: inout Reader,
                                         formats: ConfigFormats) throws -> WindowInfo {
        let window = try reader.u32()
        return WindowInfo(window: window, data: try decodeData(from: &reader, window: window, formats: formats))
    }

    private static func encode(data values: [WindowData], for window: UInt32,
                               into writer: inout Writer, formats: ConfigFormats) throws {
        try encode(data: values, using: formats.format(for: window), into: &writer, formats: formats)
    }

    private static func encode(data values: [WindowData], using format: Format,
                               into writer: inout Writer, formats: ConfigFormats) throws {
        let attrs = formats[format]
        let maskLength = attrs.count / 8 + 1
        var mask = [UInt8](repeating: 0, count: maskLength)
        var ordered: [(Attribute, Value)] = []
        let byName = Dictionary(values.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
        for (index, attr) in attrs.enumerated() {
            guard let value = byName[attr.name] else { continue }
            try validate(value, for: attr)
            mask[index / 8] |= UInt8(1 << (7 - index % 8))
            ordered.append((attr, value))
        }
        writer.append(mask)
        for (attr, value) in ordered { try encode(value, for: attr, into: &writer) }
    }

    private static func decodeData(from reader: inout Reader, window: UInt32,
                                   formats: ConfigFormats) throws -> [WindowData] {
        try decodeData(from: &reader, using: formats.format(for: window), formats: formats)
    }

    private static func decodeData(from reader: inout Reader, using format: Format,
                                   formats: ConfigFormats) throws -> [WindowData] {
        let attrs = formats[format]
        let maskLength = attrs.count / 8 + 1
        let mask = try reader.bytes(count: maskLength)
        var result: [WindowData] = []
        for (index, attr) in attrs.enumerated() where mask[index / 8] & UInt8(1 << (7 - index % 8)) != 0 {
            let count = attr.isList ? try reader.count() : 0
            let value: Value
            switch attr.size {
            case 8:
                if attr.isList { value = .chars(try reader.bytes(count: count)) }
                else { value = .scalar(UInt32(try reader.u8())) }
            case 16:
                if attr.isList { value = .shorts(try (0..<count).map { _ in try reader.u16() }) }
                else { value = .scalar(UInt32(try reader.u16())) }
            case 32:
                if attr.isList { value = .longs(try (0..<count).map { _ in try reader.u32() }) }
                else { value = .scalar(try reader.u32()) }
            default: throw CodecError.invalidAttribute(attr.name)
            }
            result.append(WindowData(name: attr.name, value: value))
        }
        return result
    }

    private static func validate(_ value: Value, for attr: Attribute) throws {
        let valid: Bool
        switch (attr.size, attr.isList, value) {
        case (8, false, .scalar(let v)): valid = v <= UInt32(UInt8.max)
        case (16, false, .scalar(let v)): valid = v <= UInt32(UInt16.max)
        case (32, false, .scalar): valid = true
        case (8, true, .chars): valid = true
        case (16, true, .shorts): valid = true
        case (32, true, .longs): valid = true
        default: valid = false
        }
        guard valid else { throw CodecError.invalidValue(attr.name) }
    }

    private static func encode(_ value: Value, for attr: Attribute,
                               into writer: inout Writer) throws {
        try validate(value, for: attr)
        switch value {
        case .scalar(let scalar):
            switch attr.size {
            case 8: writer.u8(UInt8(scalar))
            case 16: writer.u16(UInt16(scalar))
            case 32: writer.u32(scalar)
            default: throw CodecError.invalidAttribute(attr.name)
            }
        case .chars(let values):
            try writer.count(values.count); writer.append(values)
        case .shorts(let values):
            try writer.count(values.count); for value in values { writer.u16(value) }
        case .longs(let values):
            try writer.count(values.count); for value in values { writer.u32(value) }
        }
    }

    private struct Writer {
        var data = Data()
        mutating func append(_ bytes: [UInt8]) { data.append(contentsOf: bytes) }
        mutating func u8(_ value: UInt8) { data.append(value) }
        mutating func bool(_ value: Bool) { u8(value ? 1 : 0) }
        mutating func u16(_ value: UInt16) { u8(UInt8(value >> 8)); u8(UInt8(value & 0xFF)) }
        mutating func u32(_ value: UInt32) {
            u16(UInt16(value >> 16)); u16(UInt16(value & 0xFFFF))
        }
        mutating func count(_ value: Int) throws {
            guard (0...Int(UInt16.max)).contains(value) else { throw CodecError.countOutOfRange(value) }
            u16(UInt16(value))
        }
        mutating func string(_ value: String) throws {
            let encoded = Array(value.utf8)
            try count(encoded.count); data.append(contentsOf: encoded)
        }
    }

    private struct Reader {
        let data: Data
        var offset = 0
        init(_ data: Data) { self.data = data }

        mutating func bytes(count: Int) throws -> [UInt8] {
            guard count >= 0, offset <= data.count, count <= data.count - offset else {
                throw CodecError.truncated(offset: offset, needed: max(count, 0))
            }
            defer { offset += count }
            return Array(data[offset..<(offset + count)])
        }
        mutating func u8() throws -> UInt8 { try bytes(count: 1)[0] }
        mutating func bool() throws -> Bool { try u8() != 0 }
        mutating func u16() throws -> UInt16 {
            let b = try bytes(count: 2); return UInt16(b[0]) << 8 | UInt16(b[1])
        }
        mutating func u32() throws -> UInt32 {
            let hi = UInt32(try u16()), lo = UInt32(try u16()); return hi << 16 | lo
        }
        mutating func count() throws -> Int { Int(try u16()) }
        mutating func string() throws -> String {
            let byteCount = try count()
            return String(decoding: try bytes(count: byteCount), as: UTF8.self)
        }
        mutating func finish() throws {
            guard offset == data.count else { throw CodecError.trailingBytes(data.count - offset) }
        }
    }

    /// Stateful counterpart to the C library's per-screen format cache.
    /// `EXTENSIONS` starts a fresh negotiation; the `CONFIG_FORMAT` reply
    /// determines the packing tables used by subsequent state messages.
    public struct Session: Sendable {
        public private(set) var formats = ConfigFormats()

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
