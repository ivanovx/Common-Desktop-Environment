import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Session-local message router. Each process owns one connection; registered
/// operation/class/file patterns receive matching requests and notices.
public final class ToolTalkBroker {
    private struct Registration {
        let pattern: ToolTalkPattern
        let clientID: String
    }

    private final class Connection {
        let descriptor: Int32
        let sendLock = NSLock()
        var clientID: String?

        init(_ descriptor: Int32) { self.descriptor = descriptor }

        func send(_ packet: ToolTalkPacket) throws {
            sendLock.lock(); defer { sendLock.unlock() }
            try UnixSocket.send(packet, on: descriptor)
        }
    }

    public let socketPath: String
    private let stateLock = NSLock()
    private var connections: [String: Connection] = [:]
    private var registrations: [Registration] = []
    private var requestSenders: [String: String] = [:]
    private var listener: Int32 = -1

    public init(socketPath: String) throws {
        guard socketPath.utf8.count < 104 else { throw ToolTalkError.invalidSocketPath }
        self.socketPath = socketPath
        let parent = URL(fileURLWithPath: socketPath).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: socketPath) {
            throw ToolTalkError.connectionFailed("socket path already exists: \(socketPath)")
        }
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        guard fd >= 0 else { throw ToolTalkError.connectionFailed(String(cString: strerror(errno))) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { bytes in
            bytes.initializeMemory(as: UInt8.self, repeating: 0)
            socketPath.utf8.copyBytes(to: bytes.bindMemory(to: UInt8.self))
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Glibc.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let message = String(cString: strerror(errno))
            _ = close(fd)
            throw ToolTalkError.connectionFailed("cannot bind \(socketPath): \(message)")
        }
        guard listen(fd, 64) == 0 else {
            let message = String(cString: strerror(errno))
            _ = close(fd)
            _ = unlink(socketPath)
            throw ToolTalkError.connectionFailed("cannot listen on \(socketPath): \(message)")
        }
        listener = fd
        _ = chmod(socketPath, mode_t(0o600))
    }

    deinit {
        if listener >= 0 { _ = close(listener) }
        _ = unlink(socketPath)
    }

    public func run() throws {
        guard listener >= 0 else { throw ToolTalkError.connectionFailed("listener is closed") }
        FileHandle.standardError.write(Data("ttsession-swift: listening on \(socketPath)\n".utf8))
        while true {
            let client = accept(listener, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                throw ToolTalkError.connectionFailed(String(cString: strerror(errno)))
            }
            Thread.detachNewThread { [weak self] in self?.serve(client) }
        }
    }

    private func serve(_ descriptor: Int32) {
        let connection = Connection(descriptor)
        defer {
            detach(connection)
            _ = shutdown(descriptor, Int32(SHUT_RDWR))
            _ = close(descriptor)
        }
        do {
            let hello = try UnixSocket.receive(on: descriptor)
            guard hello.kind == .hello, let clientID = hello.processID, !clientID.isEmpty else {
                try connection.send(ToolTalkPacket(kind: .error, error: "first packet must identify the client"))
                return
            }
            stateLock.lock()
            if connections[clientID] != nil {
                stateLock.unlock()
                try connection.send(ToolTalkPacket(kind: .error, error: "process ID is already connected"))
                return
            }
            connection.clientID = clientID
            connections[clientID] = connection
            stateLock.unlock()
            try connection.send(ToolTalkPacket(kind: .reply, processID: clientID))

            while true {
                let packet = try UnixSocket.receive(on: descriptor)
                try handle(packet, from: connection)
            }
        } catch {
            if !(error is ToolTalkError) || (error as? ToolTalkError).map({
                if case .connectionFailed = $0 { return false }; return true
            }) == true {
                FileHandle.standardError.write(Data("ttsession-swift: client: \(error.localizedDescription)\n".utf8))
            }
        }
    }

    private func handle(_ packet: ToolTalkPacket, from connection: Connection) throws {
        guard let clientID = connection.clientID, packet.processID == clientID else {
            try connection.send(ToolTalkPacket(kind: .error, error: "packet process ID does not match connection"))
            return
        }
        switch packet.kind {
        case .register:
            guard let encoded = packet.arguments.first,
                  let data = Data(base64Encoded: encoded),
                  let pattern = try? JSONDecoder().decode(ToolTalkPattern.self, from: data) else {
                try connection.send(ToolTalkPacket(kind: .error, error: "invalid registration pattern"))
                return
            }
            stateLock.lock()
            registrations.removeAll { $0.clientID == clientID && $0.pattern == pattern }
            registrations.append(Registration(pattern: pattern, clientID: clientID))
            stateLock.unlock()
            try connection.send(ToolTalkPacket(kind: .reply, processID: clientID))

        case .unregister:
            stateLock.lock()
            registrations.removeAll { $0.clientID == clientID }
            stateLock.unlock()
            try connection.send(ToolTalkPacket(kind: .reply, processID: clientID))

        case .send:
            guard let operation = packet.operation, let messageClass = packet.messageClass,
                  messageClass != .reply else {
                try connection.send(ToolTalkPacket(kind: .error, error: "send requires operation and request/notice class"))
                return
            }
            var message = packet
            if message.messageID == nil { message.messageID = UUID().uuidString }
            let recipients: [Connection]
            stateLock.lock()
            let recipientIDs = Set(registrations.filter { $0.pattern.matches(message) }
                .map(\.clientID).filter { $0 != clientID })
            recipients = recipientIDs.compactMap { connections[$0] }
            if messageClass == .request { requestSenders[message.messageID!] = clientID }
            stateLock.unlock()

            var deliveryErrors: [String] = []
            for recipient in recipients {
                do { try recipient.send(ToolTalkPacket(kind: .deliver, processID: clientID,
                                                       messageID: message.messageID,
                                                       operation: operation,
                                                       messageClass: messageClass,
                                                       arguments: message.arguments,
                                                       fileURL: message.fileURL)) }
                catch { deliveryErrors.append(error.localizedDescription) }
            }
            if recipients.isEmpty && messageClass == .request {
                stateLock.lock(); requestSenders.removeValue(forKey: message.messageID!); stateLock.unlock()
            }
            let ackError = recipients.isEmpty && messageClass == .request ? "no registered handler for \(operation)" : nil
            try connection.send(ToolTalkPacket(kind: .reply, processID: clientID,
                                                messageID: message.messageID,
                                                arguments: [String(recipients.count)],
                                                error: ackError ?? deliveryErrors.first))

        case .reply:
            guard let requestID = packet.replyTo else {
                try connection.send(ToolTalkPacket(kind: .error, error: "reply packet has no replyTo"))
                return
            }
            stateLock.lock()
            let senderID = requestSenders.removeValue(forKey: requestID)
            let recipient = senderID.flatMap { connections[$0] }
            stateLock.unlock()
            guard let recipient else {
                try connection.send(ToolTalkPacket(kind: .error, error: "request is no longer pending"))
                return
            }
            try recipient.send(ToolTalkPacket(kind: .deliver, processID: clientID,
                                               messageID: UUID().uuidString, replyTo: requestID,
                                               operation: packet.operation,
                                               messageClass: .reply,
                                               arguments: packet.arguments, fileURL: packet.fileURL))
            try connection.send(ToolTalkPacket(kind: .reply, processID: clientID))

        case .hello, .deliver, .error:
            try connection.send(ToolTalkPacket(kind: .error, error: "packet kind is not valid from a client"))
        }
    }

    private func detach(_ connection: Connection) {
        guard let clientID = connection.clientID else { return }
        stateLock.lock(); defer { stateLock.unlock() }
        if connections[clientID] === connection { connections.removeValue(forKey: clientID) }
        registrations.removeAll { $0.clientID == clientID }
        requestSenders = requestSenders.filter { $0.value != clientID }
    }
}
