// The D-Bus types other desktops use in their interfaces (notifications):
// anything can be read, the simple ones can be written.

import CDBus

public enum BusValue: Equatable, Sendable {
    case string(String)
    /// Every integer type but the two below.
    case integer(Int64)
    case int32(Int32)
    case uint32(UInt32)
    case bool(Bool)
    case double(Double)
    case bytes([UInt8])
    case strings([String])
    /// An array of something else, or a structure.
    case list([BusValue])
    case dictionary([String: BusValue])

    public var string: String? { if case .string(let value) = self { value } else { nil } }
    public var strings: [String]? { if case .strings(let value) = self { value } else { nil } }
    public var bytes: [UInt8]? { if case .bytes(let value) = self { value } else { nil } }
    public var list: [BusValue]? { if case .list(let value) = self { value } else { nil } }
    public var dictionary: [String: BusValue]? { if case .dictionary(let value) = self { value } else { nil } }
    public var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
    public var integer: Int? {
        switch self {
        case .integer(let value): Int(value)
        case .int32(let value): Int(value)
        case .uint32(let value): Int(value)
        default: nil
        }
    }

    // MARK: reading

    /// The arguments of `message`.
    static func values(of message: OpaquePointer) -> [BusValue] {
        var iter = DBusMessageIter()
        guard dbus_message_iter_init(message, &iter) != 0 else { return [] }
        return list(&iter)
    }

    private static func list(_ iter: inout DBusMessageIter) -> [BusValue] {
        var result: [BusValue] = []
        while dbus_message_iter_get_arg_type(&iter) != 0 {
            if let value = read(&iter) { result.append(value) }
            dbus_message_iter_next(&iter)
        }
        return result
    }

    private static func basic<T>(_ iter: inout DBusMessageIter, _ empty: T) -> T {
        var value = empty
        withUnsafeMutablePointer(to: &value) { dbus_message_iter_get_basic(&iter, $0) }
        return value
    }

    private static func read(_ iter: inout DBusMessageIter) -> BusValue? {
        let type = dbus_message_iter_get_arg_type(&iter)
        guard type > 0, let code = UInt8(exactly: type) else { return nil }
        switch Character(UnicodeScalar(code)) {
        case "s", "o", "g":
            let text: UnsafePointer<CChar>? = basic(&iter, nil)
            return .string(text.map { String(cString: $0) } ?? "")
        case "y": return .integer(Int64(basic(&iter, UInt8(0))))
        case "n": return .integer(Int64(basic(&iter, Int16(0))))
        case "q": return .integer(Int64(basic(&iter, UInt16(0))))
        case "i": return .int32(basic(&iter, 0))
        case "u": return .uint32(basic(&iter, 0))
        case "x": return .integer(basic(&iter, 0))
        case "t": return .integer(Int64(truncatingIfNeeded: basic(&iter, UInt64(0))))
        case "b": return .bool(basic(&iter, UInt32(0)) != 0)
        case "d": return .double(basic(&iter, 0))
        case "v":
            var inner = DBusMessageIter()
            dbus_message_iter_recurse(&iter, &inner)
            return read(&inner)
        case "r":
            var inner = DBusMessageIter()
            dbus_message_iter_recurse(&iter, &inner)
            return .list(list(&inner))
        case "a": return array(&iter)
        default: return nil // a file descriptor: nobody here takes one
        }
    }

    private static func array(_ iter: inout DBusMessageIter) -> BusValue {
        let element = dbus_message_iter_get_element_type(&iter)
        var inner = DBusMessageIter()
        dbus_message_iter_recurse(&iter, &inner)
        switch element {
        case Int32(UInt8(ascii: "y")):
            var pointer: UnsafeMutableRawPointer?
            var count: Int32 = 0
            dbus_message_iter_get_fixed_array(&inner, &pointer, &count)
            return .bytes(pointer.map { Array(UnsafeRawBufferPointer(start: $0, count: Int(count))) } ?? [])
        case Int32(UInt8(ascii: "s")):
            return .strings(list(&inner).compactMap(\.string))
        case Int32(UInt8(ascii: "e")):
            var result: [String: BusValue] = [:]
            while dbus_message_iter_get_arg_type(&inner) != 0 {
                var entry = DBusMessageIter()
                dbus_message_iter_recurse(&inner, &entry)
                if let key = read(&entry)?.string, dbus_message_iter_next(&entry) != 0 { result[key] = read(&entry) }
                dbus_message_iter_next(&inner)
            }
            return .dictionary(result)
        default: return .list(list(&inner))
        }
    }

    // MARK: writing

    static func append(_ values: [BusValue], to message: OpaquePointer) {
        var iter = DBusMessageIter()
        dbus_message_iter_init_append(message, &iter)
        for value in values { value.append(&iter) }
    }

    private static func append<T>(_ iter: inout DBusMessageIter, _ type: Unicode.Scalar, _ value: T) {
        withUnsafePointer(to: value) { _ = dbus_message_iter_append_basic(&iter, Int32(type.value), $0) }
    }

    private func append(_ iter: inout DBusMessageIter) {
        func text(_ iter: inout DBusMessageIter, _ value: String) {
            value.withCString { Self.append(&iter, "s", UnsafePointer<CChar>?.some($0)) }
        }
        switch self {
        case .string(let value): text(&iter, value)
        case .int32(let value): Self.append(&iter, "i", value)
        case .uint32(let value): Self.append(&iter, "u", value)
        case .integer(let value): Self.append(&iter, "x", value)
        case .bool(let value): Self.append(&iter, "b", UInt32(value ? 1 : 0))
        case .double(let value): Self.append(&iter, "d", value)
        case .strings(let values):
            var array = DBusMessageIter()
            dbus_message_iter_open_container(&iter, Int32(UInt8(ascii: "a")), "s", &array)
            for value in values { text(&array, value) }
            dbus_message_iter_close_container(&iter, &array)
        case .bytes, .list, .dictionary:
            assertionFailure("not written by this desktop")
        }
    }
}

extension BusRequest {
    /// The arguments as they are, for interfaces that are not CDE's.
    public var values: [BusValue] { BusValue.values(of: message) }

    /// Answers the request with `values`. Any thread.
    public func reply(values: [BusValue]) { finish(values) }
}

extension DesktopBus {
    /// Broadcasts signal `member` of `interface` from the object `path`.
    public func emit(path: String, interface: String, member: String, _ values: [BusValue]) {
        queue.async { [self] in
            guard let message = dbus_message_new_signal(path, interface, member) else { return }
            BusValue.append(values, to: message)
            transmit(message)
            dbus_message_unref(message)
        }
    }
}
