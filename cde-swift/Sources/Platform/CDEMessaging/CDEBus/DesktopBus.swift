// The message bus of the desktop: the D-Bus session bus, through libdbus-1.
//
// CDE operations (Display_Lock, XSession_Exit, DtDtsCache, ...) keep their
// names. A request for operation OP is a method call
//
//     destination org.cde.Handler.OP, path /org/cde/Handler,
//     interface org.cde.Handler, member OP, arguments (s a(siay))
//
// and a notice is the signal org.cde.Notice.OP on /org/cde/Notice with the
// same arguments. The string is the file the message is about ("" for
// none); each entry is (vtype, mode, value bytes), as in the action
// database. The reply carries a(siay): all the arguments, the output ones
// filled in. A
// program handles OP by owning the name org.cde.Handler.OP; D-Bus starts
// one that is not running from a .service file, if there is one.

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

/// A method call this program answers.
public final class BusRequest: @unchecked Sendable {
    public let member: String
    /// The file the request is about, if any.
    public let file: String?
    public let arguments: [BusArgument]
    let message: OpaquePointer
    private let bus: DesktopBus
    private let desktopCall: Bool
    private var answered = false

    init(message: OpaquePointer, member: String, file: String?, arguments: [BusArgument],
         desktopCall: Bool, bus: DesktopBus) {
        dbus_message_ref(message)
        self.message = message
        self.member = member
        self.file = file
        self.arguments = arguments
        self.desktopCall = desktopCall
        self.bus = bus
    }

    deinit {
        if !answered { bus.answer(message, with: nil, error: (Self.failedName, "No answer")) }
        dbus_message_unref(message)
    }

    static let failedName = "org.cde.Error.Failed"
    static let canceledName = "org.cde.Error.Canceled"

    /// Answers the request; `results` are its output arguments. Any thread.
    public func reply(_ results: [BusArgument] = []) {
        guard !answered else { return }
        answered = true
        bus.answer(message, with: desktopCall ? results : nil, error: nil)
    }

    func finish(_ values: [BusValue]) {
        guard !answered else { return }
        answered = true
        bus.answer(message, with: nil, values: values, error: nil)
    }

    public func fail(_ reason: String = "Failed", canceled: Bool = false) {
        guard !answered else { return }
        answered = true
        bus.answer(message, with: nil, error: (canceled ? Self.canceledName : Self.failedName, reason))
    }
}

/// A connection to the session bus. All callbacks run on `queue`; the
/// methods may be called from any thread.
public final class DesktopBus: @unchecked Sendable {
    public static let handlerPath = "/org/cde/Handler"
    public static let handlerInterface = "org.cde.Handler"
    public static let noticePath = "/org/cde/Notice"
    public static let noticeInterface = "org.cde.Notice"

    /// The bus name that handles `operation`.
    public static func handlerName(_ operation: String) -> String {
        "org.cde.Handler." + memberName(operation)
    }

    /// `operation` as a D-Bus member name: letters, digits and _, not
    /// starting with a digit.
    public static func memberName(_ operation: String) -> String {
        var name = String(operation.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") ? $0 : "_" })
        if name.first?.isNumber ?? true { name = "_" + name }
        return name
    }

    public let queue: DispatchQueue
    /// The connection broke; runs once on `queue`.
    public var onLost: (() -> Void)?

    private var connection: OpaquePointer?
    private var source: DispatchSourceRead?
    private var methods: [String: (BusRequest) -> Void] = [:]   // "interface member"
    private var notices: [String: (String, [BusArgument]) -> Void] = [:]  // member
    private var allNotices: ((String, [BusArgument]) -> Void)?
    private let queueKey = DispatchSpecificKey<ObjectIdentifier>()

    /// Connects to the session bus. Throws `.unavailable` when there is none.
    public init(queue: DispatchQueue = DispatchQueue(label: "cde.bus")) throws {
        self.queue = queue
        var error = DBusError()
        dbus_error_init(&error)
        defer { dbus_error_free(&error) }
        // The address as it is now: libdbus remembers the first one it saw,
        // and dtsession sets it when it starts the bus.
        let connection: OpaquePointer?
        if let address = ProcessInfo.processInfo.environment["DBUS_SESSION_BUS_ADDRESS"], !address.isEmpty {
            connection = dbus_connection_open_private(address, &error)
            if let connection, dbus_bus_register(connection, &error) == 0 {
                dbus_connection_close(connection)
                dbus_connection_unref(connection)
                throw BusError.unavailable(Self.text(error))
            }
        } else {
            connection = dbus_bus_get_private(DBUS_BUS_SESSION, &error)
        }
        guard let connection else { throw BusError.unavailable(Self.text(error)) }
        dbus_connection_set_exit_on_disconnect(connection, 0)
        self.connection = connection
        let context = Unmanaged.passUnretained(self).toOpaque()
        _ = dbus_connection_add_filter(connection, { _, message, context in
            guard let message, let context else { return DBUS_HANDLER_RESULT_NOT_YET_HANDLED }
            let bus = Unmanaged<DesktopBus>.fromOpaque(context).takeUnretainedValue()
            return bus.received(message) ? DBUS_HANDLER_RESULT_HANDLED : DBUS_HANDLER_RESULT_NOT_YET_HANDLED
        }, context, nil)
        var descriptor: Int32 = -1
        if dbus_connection_get_unix_fd(connection, &descriptor) != 0 {
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in self?.pump(read: true) }
            self.source = source
            source.resume()
        }
        queue.setSpecific(key: queueKey, value: ObjectIdentifier(self))
    }

    deinit { closeConnection() }

    /// Runs `body` on `queue`, directly when already there (handlers may
    /// call back into the bus).
    private func onQueue<T>(_ body: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: queueKey) == ObjectIdentifier(self) { return try body() }
        return try queue.sync(execute: body)
    }

    /// The unique name of this connection (":1.42").
    public var uniqueName: String? {
        onQueue { connection.flatMap { dbus_bus_get_unique_name($0) }.map { String(cString: $0) } }
    }

    // MARK: sending

    /// Sends request `operation` to its handler. `completion` runs once on
    /// `queue` with the output arguments or the error.
    public func request(_ operation: String, file: String? = nil, _ arguments: [BusArgument],
                        completion: @escaping (Result<[BusArgument], BusError>) -> Void) {
        queue.async { [self] in
            guard let connection else { return completion(.failure(.unavailable("not connected"))) }
            guard let message = dbus_message_new_method_call(
                Self.handlerName(operation), Self.handlerPath, Self.handlerInterface, Self.memberName(operation)) else {
                return completion(.failure(.failed("out of memory")))
            }
            Self.append(arguments, file: file ?? "", to: message)
            var pending: OpaquePointer?
            let sent = dbus_connection_send_with_reply(connection, message, &pending, Int32.max) != 0
            dbus_message_unref(message)
            guard sent, let pending else { return completion(.failure(.unavailable("disconnected"))) }
            let box = Unmanaged.passRetained(ReplyBox(operation: operation, completion: completion)).toOpaque()
            _ = dbus_pending_call_set_notify(pending, { pending, context in
                guard let pending, let context else { return }
                let box = Unmanaged<ReplyBox>.fromOpaque(context).takeUnretainedValue()
                let reply = dbus_pending_call_steal_reply(pending)
                box.finish(reply)
                if let reply { dbus_message_unref(reply) }
            }, box, { context in
                if let context { Unmanaged<ReplyBox>.fromOpaque(context).release() }
            })
            dbus_pending_call_unref(pending)
            dbus_connection_flush(connection)
            pump(read: false)
        }
    }

    /// Broadcasts notice `operation`.
    public func notify(_ operation: String, file: String? = nil, _ arguments: [BusArgument] = []) {
        queue.async { [self] in
            guard let connection,
                  let message = dbus_message_new_signal(Self.noticePath, Self.noticeInterface,
                                                        Self.memberName(operation)) else { return }
            Self.append(arguments, file: file ?? "", to: message)
            _ = dbus_connection_send(connection, message, nil)
            dbus_message_unref(message)
            dbus_connection_flush(connection)
        }
    }

    /// Sends a finished message; on `queue`.
    func transmit(_ message: OpaquePointer) {
        guard let connection else { return }
        _ = dbus_connection_send(connection, message, nil)
        dbus_connection_flush(connection)
    }

    // MARK: receiving

    /// Handles requests for `operations`: owns org.cde.Handler.OP for each.
    /// Throws when another program handles one of them already.
    public func handle(_ operations: [String], _ handler: @escaping (BusRequest) -> Void) throws {
        for operation in operations {
            try serve(name: Self.handlerName(operation), interface: Self.handlerInterface,
                      members: [Self.memberName(operation)], handler)
        }
    }

    /// Answers `members` of `interface` (any object path) and owns `name`:
    /// e.g. org.freedesktop.ScreenSaver.
    public func serve(name: String, interface: String, members: [String],
                      _ handler: @escaping (BusRequest) -> Void) throws {
        try onQueue {
            guard let connection else { throw BusError.unavailable("not connected") }
            for member in members { methods[interface + " " + member] = handler }
            var error = DBusError()
            dbus_error_init(&error)
            let result = dbus_bus_request_name(connection, name, UInt32(DBUS_NAME_FLAG_DO_NOT_QUEUE), &error)
            defer { dbus_error_free(&error) }
            guard result == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER || result == DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER else {
                for member in members { methods[interface + " " + member] = nil }
                throw BusError.failed(dbus_error_is_set(&error) != 0 ? Self.text(error) : "\(name) is taken")
            }
        }
    }

    /// Calls `handler` for the notices `operations`, or for every notice
    /// when `operations` is empty.
    public func observe(_ operations: [String] = [], _ handler: @escaping (String, [BusArgument]) -> Void) throws {
        try onQueue {
            guard let connection else { throw BusError.unavailable("not connected") }
            if operations.isEmpty { allNotices = handler }
            for operation in operations { notices[Self.memberName(operation)] = handler }
            var error = DBusError()
            dbus_error_init(&error)
            defer { dbus_error_free(&error) }
            dbus_bus_add_match(connection, "type='signal',interface='\(Self.noticeInterface)'", &error)
            if dbus_error_is_set(&error) != 0 { throw BusError.failed(Self.text(error)) }
        }
    }

    public func close() {
        onQueue { closeConnection() }
    }

    // MARK: internals (on `queue`)

    private func closeConnection() {
        source?.cancel()
        source = nil
        if let connection {
            dbus_connection_close(connection)
            dbus_connection_unref(connection)
        }
        connection = nil
    }

    /// Reads what arrived and runs the handlers.
    private func pump(read: Bool) {
        guard let connection else { return }
        if read, dbus_connection_read_write(connection, 0) == 0 {
            lose()
            return
        }
        while dbus_connection_dispatch(connection) == DBUS_DISPATCH_DATA_REMAINS {}
        if dbus_connection_get_is_connected(connection) == 0 { lose() }
    }

    private func lose() {
        closeConnection()
        let lost = onLost
        onLost = nil
        lost?()
    }

    /// The filter: true when the message was ours.
    fileprivate func received(_ message: OpaquePointer) -> Bool {
        let type = dbus_message_get_type(message)
        guard let interface = dbus_message_get_interface(message).map({ String(cString: $0) }),
              let member = dbus_message_get_member(message).map({ String(cString: $0) }) else { return false }
        if type == DBUS_MESSAGE_TYPE_METHOD_CALL, let handler = methods[interface + " " + member] {
            let desktopCall = interface == Self.handlerInterface
            let (file, arguments) = desktopCall ? Self.arguments(of: message) : (nil, [])
            handler(BusRequest(message: message, member: member, file: file, arguments: arguments,
                               desktopCall: desktopCall, bus: self))
            return true
        }
        if type == DBUS_MESSAGE_TYPE_SIGNAL, interface == Self.noticeInterface,
           let handler = notices[member] ?? allNotices {
            handler(member, Self.arguments(of: message).arguments)
            return true
        }
        return false
    }

    fileprivate func answer(_ request: OpaquePointer, with results: [BusArgument]?, values: [BusValue] = [],
                            error: (String, String)?) {
        let send = { [self] in
            guard let connection, dbus_message_get_no_reply(request) == 0 else { return }
            let reply = error.map { dbus_message_new_error(request, $0.0, $0.1) } ?? dbus_message_new_method_return(request)
            guard let reply else { return }
            if let results { Self.append(results, to: reply) }
            if !values.isEmpty { BusValue.append(values, to: reply) }
            _ = dbus_connection_send(connection, reply, nil)
            dbus_message_unref(reply)
            dbus_connection_flush(connection)
        }
        if DispatchQueue.getSpecific(key: queueKey) == ObjectIdentifier(self) {
            send()
        } else {
            dbus_message_ref(request)
            queue.async { send(); dbus_message_unref(request) }
        }
    }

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

/// Waits for the reply of one request.
private final class ReplyBox {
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
