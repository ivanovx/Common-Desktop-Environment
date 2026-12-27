// Actions of type TT_MSG (DtSvc ActionTt.c). The action database keeps the
// ToolTalk words; the messages go over the D-Bus session bus (CDEBus).

import CDEBus
import DtSvcCore
import Foundation

/// The answer to a request, by the argument of the message.
struct MessageReply {
    var values: [Int: [UInt8]] = [:]
    /// Set when nobody could do it.
    var failure: String?
    /// The user stopped it; there is nothing to report.
    var isCanceled = false
}

public final class MessageSender: @unchecked Sendable {
    /// One connection for the program.
    public static let shared = MessageSender()

    private let lock = NSLock()
    private var bus: DesktopBus?
    private let connect: () throws -> DesktopBus

    public init(connect: @escaping () throws -> DesktopBus = { try DesktopBus(queue: DispatchQueue(label: "DtSvc.bus")) }) {
        self.connect = connect
    }

    /// The connection, opened on first use and again after it broke.
    private func connection() throws -> DesktopBus {
        lock.lock()
        defer { lock.unlock() }
        if let bus { return bus }
        let bus = try connect()
        bus.onLost = { [weak self] in
            MessageLog.shared.log(.warning, "The desktop message bus went away.")
            self?.dropConnection()
        }
        self.bus = bus
        return bus
    }

    private func dropConnection() {
        lock.lock()
        let bus = self.bus
        self.bus = nil
        lock.unlock()
        bus?.close()
    }

    /// Ends the connection that `send` opened.
    public func close() { dropConnection() }

    /// `completion` runs once: for a notice as soon as it is sent, for a
    /// request when it is answered.
    func send(_ plan: MessagePlan, completion: @escaping (Result<MessageReply, ActionError>) -> Void) {
        let bus: DesktopBus
        do { bus = try connection() } catch {
            return completion(.failure(.message(Self.explain(error))))
        }
        let arguments = plan.arguments.map { argument in
            let bytes: [UInt8] = switch argument.value {
            case .none: []
            case .text(let text): Array(text.utf8)
            case .bytes(let bytes): bytes
            case .integer(let number): Array(String(number).utf8)
            }
            let mode: BusArgument.Mode = switch argument.mode {
            case .input: .input
            case .output: .output
            case .both: .both
            }
            return BusArgument(type: argument.type, mode: mode, bytes: bytes)
        }
        // The handler is another process: the file by its whole path.
        let file = plan.file.map { $0.hasPrefix("/") ? $0
            : URL(fileURLWithPath: $0, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/")).path }
        guard plan.messageClass == .request else {
            bus.notify(plan.operation, file: file, arguments)
            return completion(.success(MessageReply()))
        }
        bus.request(plan.operation, file: file, arguments) { answer in
            var reply = MessageReply()
            switch answer {
            case .success(let results):
                for (index, argument) in results.enumerated() where argument.mode != .input {
                    reply.values[index] = argument.bytes
                }
            case .failure(.canceled):
                reply.isCanceled = true
                reply.failure = BusError.canceled.description
            case .failure(.unavailable(let why)):
                return completion(.failure(.message(Self.explain(BusError.unavailable(why)))))
            case .failure(let error):
                reply.failure = error.description
            }
            completion(.success(reply))
        }
    }

    private static func explain(_ error: Error) -> String {
        "The desktop message could not be sent:\n\(error)"
    }
}
