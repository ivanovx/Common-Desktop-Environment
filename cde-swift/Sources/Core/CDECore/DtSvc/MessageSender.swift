// Actions of type TT_MSG (DtSvc ActionTt.c).

import DtSvcCore
import Foundation
import ToolTalkSwift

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

    private let client: ToolTalkClient
    private let queue = DispatchQueue(label: "DtSvc.ToolTalk")
    private var source: DispatchSourceRead?

    public init(client: ToolTalkClient = .shared) { self.client = client }

    /// Connects unless the program is connected already; then the program
    /// itself receives the messages, and the answers with them.
    private func connect() throws {
        if (try? client.defaultProcid()) != nil { return }
        try client.open()
        let source = DispatchSource.makeReadSource(fileDescriptor: try client.fileDescriptor(), queue: queue)
        source.setEventHandler { [weak self] in self?.receive() }
        self.source = source
        source.resume()
    }

    private func receive() {
        do {
            while let message = try client.receive() {
                if message.messageClass == .request && message.state == .sent { _ = try? message.reject() }
                message.destroy()
            }
        } catch {
            MessageLog.shared.log(.warning, "ToolTalk connection lost: \(error)")
            source?.cancel()
            source = nil
            _ = try? client.close()
        }
    }

    /// Ends a connection that `send` opened.
    public func close() {
        queue.sync {
            guard let source else { return }
            source.cancel()
            self.source = nil
            _ = try? client.close()
        }
    }

    /// `completion` runs once: for a notice as soon as it is sent, for a
    /// request when it is answered.
    func send(_ plan: MessagePlan, completion: @escaping (Result<MessageReply, ActionError>) -> Void) {
        queue.async { [self] in
            do {
                try connect()
                let message = try client.createMessage(plan.messageClass == .request ? .request : .notice,
                                                       scope: scope(plan.scope), op: plan.operation)
                if let file = plan.file { message.setFile(file) }
                for argument in plan.arguments {
                    let value: TtArg.Value = switch argument.value {
                    case .none: .unset
                    case .text(let text): .bytes(Array(text.utf8))
                    case .bytes(let bytes): .bytes(bytes)
                    case .integer(let number): .int(number)
                    }
                    let mode: TtMode = switch argument.mode {
                    case .input: .in
                    case .output: .out
                    case .both: .inout
                    }
                    message.addArg(mode, argument.type, value: value)
                }
                if plan.messageClass == .request {
                    message.addCallback { [weak self] message, _ in self?.answered(message, completion) ?? .proceed }
                }
                let status = try message.send()
                guard status.rawValue < TtStatus.wrnLast.rawValue else { throw status }
                if plan.messageClass == .notice {
                    message.destroy()
                    completion(.success(MessageReply()))
                }
            } catch {
                completion(.failure(.message(Self.explain(error))))
            }
        }
    }

    private func answered(_ message: TtClientMessage,
                          _ completion: @escaping (Result<MessageReply, ActionError>) -> Void) -> TtCallbackAction {
        var reply = MessageReply()
        switch message.state {
        case .handled:
            for (index, argument) in message.args.enumerated() where argument.mode != .in {
                if case .bytes(let bytes?) = argument.value { reply.values[index] = bytes }
            }
        case .failed, .rejected:
            let canceled: Int32 = 1147 // TT_DESKTOP_ECANCELED
            reply.isCanceled = message.status == canceled
            let status = TtStatus(rawValue: message.status)
            reply.failure = message.statusString.flatMap { $0.isEmpty ? nil : $0 } ?? status.message
        default:
            // TT_STARTED, and our own request when we also handle it.
            return .proceed
        }
        message.destroy()
        completion(.success(reply))
        return .processed
    }

    private func scope(_ scope: MessageScope) -> TtScope {
        switch scope {
        case .session: .session
        case .file: .file
        case .both: .both
        case .fileInSession: .fileInSession
        }
    }

    private static func explain(_ error: Error) -> String {
        let reason = (error as? TtStatus).map(\.message) ?? "\(error)"
        return "The ToolTalk message could not be sent:\n\(reason)"
    }
}
