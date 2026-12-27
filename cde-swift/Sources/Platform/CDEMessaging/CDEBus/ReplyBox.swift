import CDBus
import Foundation

/// Waits for the reply of one request.
final class ReplyBox {
    let operation: String
    let completion: (Result<[BusArgument], BusError>) -> Void

    init(operation: String, completion: @escaping (Result<[BusArgument], BusError>) -> Void) {
        self.operation = operation
        self.completion = completion
    }

    func finish(_ reply: OpaquePointer?) {
        guard let reply else { return completion(.failure(.unavailable("no reply"))) }
        guard dbus_message_get_type(reply) == DBUS_MESSAGE_TYPE_ERROR else {
            return completion(.success(DesktopBus.arguments(of: reply).arguments))
        }
        let name = dbus_message_get_error_name(reply).map { String(cString: $0) } ?? ""
        var text: UnsafePointer<CChar>?
        var iter = DBusMessageIter()
        if dbus_message_iter_init(reply, &iter) != 0, dbus_message_iter_get_arg_type(&iter) == Int32(UInt8(ascii: "s")) {
            dbus_message_iter_get_basic(&iter, &text)
        }
        let reason = text.map { String(cString: $0) } ?? name
        switch name {
        case BusRequest.canceledName: completion(.failure(.canceled))
        case "org.freedesktop.DBus.Error.ServiceUnknown", "org.freedesktop.DBus.Error.NameHasNoOwner",
             "org.freedesktop.DBus.Error.UnknownMethod":
            completion(.failure(.noHandler(operation)))
        default: completion(.failure(.failed(reason)))
        }
    }
}
