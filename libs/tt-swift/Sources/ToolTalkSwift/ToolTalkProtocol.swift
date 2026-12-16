import Foundation

/// Swift-native ToolTalk message model. The JSON transport is an interim
/// protocol for Swift clients; legacy XDR/libtt interoperability is tracked
/// separately in MIGRATION.md.
public struct ToolTalkPacket: Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case hello
        case register
        case unregister
        case send
        case deliver
        case reply
        case error
    }

    public enum MessageClass: String, Codable, Hashable, Sendable {
        case request
        case notice
        case reply
    }

    public var kind: Kind
    public var processID: String?
    public var messageID: String?
    public var replyTo: String?
    public var operation: String?
    public var messageClass: MessageClass?
    public var arguments: [String]
    public var fileURL: String?
    public var error: String?

    public init(
        kind: Kind,
        processID: String? = nil,
        messageID: String? = nil,
        replyTo: String? = nil,
        operation: String? = nil,
        messageClass: MessageClass? = nil,
        arguments: [String] = [],
        fileURL: String? = nil,
        error: String? = nil
    ) {
        self.kind = kind
        self.processID = processID
        self.messageID = messageID
        self.replyTo = replyTo
        self.operation = operation
        self.messageClass = messageClass
        self.arguments = arguments
        self.fileURL = fileURL
        self.error = error
    }
}

public struct ToolTalkPattern: Codable, Hashable, Sendable {
    public let operation: String
    public let messageClass: ToolTalkPacket.MessageClass
    public let fileURL: String?

    public init(operation: String, messageClass: ToolTalkPacket.MessageClass, fileURL: String? = nil) {
        self.operation = operation
        self.messageClass = messageClass
        self.fileURL = fileURL
    }

    public func matches(_ packet: ToolTalkPacket) -> Bool {
        guard packet.operation == operation, packet.messageClass == messageClass else { return false }
        guard let fileURL else { return true }
        return packet.fileURL == fileURL
    }
}

public enum ToolTalkError: Error, LocalizedError {
    case invalidSocketPath
    case connectionFailed(String)
    case protocolError(String)
    case brokerRejected(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSocketPath: return "ToolTalk session socket path is missing or too long"
        case .connectionFailed(let message): return "Could not connect to ToolTalk session: \(message)"
        case .protocolError(let message): return "Invalid ToolTalk packet: \(message)"
        case .brokerRejected(let message): return message
        }
    }
}
