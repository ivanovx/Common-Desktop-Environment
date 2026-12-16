import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Small native client for the Swift broker. It deliberately keeps transport
/// separate from the legacy tt_c.h API until the XDR compatibility layer lands.
public final class ToolTalkClient {
    public let processID: String
    private let descriptor: Int32
    private let lock = NSLock()

    public convenience init(processID: String = UUID().uuidString) throws {
        let environment = ProcessInfo.processInfo.environment
        let path = environment["TOOLTALK_SOCKET"]
            ?? environment["XDG_RUNTIME_DIR"].map { "\($0)/tooltalk-\(getuid()).sock" }
            ?? "\(NSHomeDirectory())/.tt/session.sock"
        try self.init(socketPath: path, processID: processID)
    }

    public init(socketPath: String, processID: String = UUID().uuidString) throws {
        descriptor = try UnixSocket.connect(path: socketPath)
        self.processID = processID
        try UnixSocket.send(ToolTalkPacket(kind: .hello, processID: processID), on: descriptor)
        let response = try UnixSocket.receive(on: descriptor)
        if response.kind == .error { throw ToolTalkError.brokerRejected(response.error ?? "unknown broker error") }
    }

    deinit { _ = close(descriptor) }

    public func register(_ pattern: ToolTalkPattern) throws {
        lock.lock(); defer { lock.unlock() }
        let data = try JSONEncoder().encode(pattern)
        let encoded = data.base64EncodedString()
        try UnixSocket.send(ToolTalkPacket(kind: .register, processID: processID, arguments: [encoded]), on: descriptor)
        try checkAcknowledgement()
    }

    public func send(operation: String, messageClass: ToolTalkPacket.MessageClass,
                     arguments: [String] = [], fileURL: String? = nil) throws {
        lock.lock(); defer { lock.unlock() }
        try UnixSocket.send(ToolTalkPacket(kind: .send, processID: processID,
                                            messageID: UUID().uuidString, operation: operation,
                                            messageClass: messageClass, arguments: arguments,
                                            fileURL: fileURL), on: descriptor)
        try checkAcknowledgement()
    }

    public func reply(to requestID: String, operation: String? = nil,
                      arguments: [String] = [], fileURL: String? = nil) throws {
        lock.lock(); defer { lock.unlock() }
        try UnixSocket.send(ToolTalkPacket(kind: .reply, processID: processID,
                                            messageID: UUID().uuidString, replyTo: requestID,
                                            operation: operation, messageClass: .reply,
                                            arguments: arguments, fileURL: fileURL), on: descriptor)
        try checkAcknowledgement()
    }

    public func receive() throws -> ToolTalkPacket {
        lock.lock(); defer { lock.unlock() }
        return try UnixSocket.receive(on: descriptor)
    }

    private func checkAcknowledgement() throws {
        let packet = try UnixSocket.receive(on: descriptor)
        if packet.kind == .error || packet.error != nil {
            throw ToolTalkError.brokerRejected(packet.error ?? "unknown broker error")
        }
    }
}
