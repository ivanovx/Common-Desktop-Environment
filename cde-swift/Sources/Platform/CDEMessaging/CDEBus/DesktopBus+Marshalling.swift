import CDBus
import Foundation

extension DesktopBus {
    // MARK: marshalling: a(siay)

    private static let typeArray = Int32(UInt8(ascii: "a"))
    private static let typeStruct = Int32(UInt8(ascii: "r"))
    private static let typeString = Int32(UInt8(ascii: "s"))
    private static let typeInt32 = Int32(UInt8(ascii: "i"))
    private static let typeByte = Int32(UInt8(ascii: "y"))

    /// Appends `file` (when given) and the arguments.
    static func append(_ arguments: [BusArgument], file: String? = nil, to message: OpaquePointer) {
        var iter = DBusMessageIter()
        dbus_message_iter_init_append(message, &iter)
        if let file {
            file.withCString { text in
                var pointer: UnsafePointer<CChar>? = text
                _ = dbus_message_iter_append_basic(&iter, typeString, &pointer)
            }
        }
        var array = DBusMessageIter()
        dbus_message_iter_open_container(&iter, typeArray, "(siay)", &array)
        for argument in arguments {
            var entry = DBusMessageIter()
            dbus_message_iter_open_container(&array, typeStruct, nil, &entry)
            argument.type.withCString { text in
                var pointer: UnsafePointer<CChar>? = text
                _ = dbus_message_iter_append_basic(&entry, typeString, &pointer)
            }
            var mode = argument.mode.rawValue
            _ = dbus_message_iter_append_basic(&entry, typeInt32, &mode)
            var bytes = DBusMessageIter()
            dbus_message_iter_open_container(&entry, typeArray, "y", &bytes)
            var empty: UInt8 = 0
            if argument.bytes.isEmpty {
                withUnsafePointer(to: &empty) { first in
                    var pointer: UnsafePointer<UInt8>? = first
                    _ = dbus_message_iter_append_fixed_array(&bytes, typeByte, &pointer, 0)
                }
            } else {
                argument.bytes.withUnsafeBufferPointer { buffer in
                    var pointer = buffer.baseAddress
                    _ = dbus_message_iter_append_fixed_array(&bytes, typeByte, &pointer, Int32(buffer.count))
                }
            }
            dbus_message_iter_close_container(&entry, &bytes)
            dbus_message_iter_close_container(&array, &entry)
        }
        dbus_message_iter_close_container(&iter, &array)
    }

    /// The file (when the message has one) and the arguments.
    static func arguments(of message: OpaquePointer) -> (file: String?, arguments: [BusArgument]) {
        var iter = DBusMessageIter()
        guard dbus_message_iter_init(message, &iter) != 0 else { return (nil, []) }
        var file: String?
        if dbus_message_iter_get_arg_type(&iter) == typeString {
            var text: UnsafePointer<CChar>?
            dbus_message_iter_get_basic(&iter, &text)
            file = text.map { String(cString: $0) }.flatMap { $0.isEmpty ? nil : $0 }
            dbus_message_iter_next(&iter)
        }
        guard dbus_message_iter_get_arg_type(&iter) == typeArray else { return (file, []) }
        var array = DBusMessageIter()
        dbus_message_iter_recurse(&iter, &array)
        var result: [BusArgument] = []
        while dbus_message_iter_get_arg_type(&array) == typeStruct {
            var entry = DBusMessageIter()
            dbus_message_iter_recurse(&array, &entry)
            var argument = BusArgument(type: "")
            if dbus_message_iter_get_arg_type(&entry) == typeString {
                var text: UnsafePointer<CChar>?
                dbus_message_iter_get_basic(&entry, &text)
                argument.type = text.map { String(cString: $0) } ?? ""
                dbus_message_iter_next(&entry)
            }
            if dbus_message_iter_get_arg_type(&entry) == typeInt32 {
                var mode: Int32 = 0
                dbus_message_iter_get_basic(&entry, &mode)
                argument.mode = BusArgument.Mode(rawValue: mode) ?? .input
                dbus_message_iter_next(&entry)
            }
            if dbus_message_iter_get_arg_type(&entry) == typeArray {
                var bytes = DBusMessageIter()
                dbus_message_iter_recurse(&entry, &bytes)
                var pointer: UnsafeMutableRawPointer?
                var count: Int32 = 0
                dbus_message_iter_get_fixed_array(&bytes, &pointer, &count)
                if let pointer, count > 0 {
                    argument.bytes = Array(UnsafeRawBufferPointer(start: pointer, count: Int(count)))
                }
            }
            result.append(argument)
            dbus_message_iter_next(&array)
        }
        return (file, result)
    }

    static func text(_ error: DBusError) -> String {
        error.message.map { String(cString: $0) } ?? "unknown error"
    }
}
