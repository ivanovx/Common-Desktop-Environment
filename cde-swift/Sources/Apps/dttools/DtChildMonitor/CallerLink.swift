// The messages between dtexec and the program that runs the action. The
// other side is libDtSvc (ActionTt.c), in the programs that are still in C.

import DtSvcCore
import Foundation
import ToolTalkSwift

final class CallerLink {
    /// `_DtActCHILD_DONE` and `_DtActCHILD_FAILED`.
    enum Outcome: Int32 { case done = 16, failed = 32 }

    /// The connection is gone; runs on the queue.
    var onLost: (() -> Void)?

    private let caller: Caller
    private let client = ToolTalkClient()
    private var source: DispatchSourceRead?
    private var isDone = false

    init(_ caller: Caller, queue: DispatchQueue) throws {
        self.caller = caller
        let procid = try client.open()
        let source = DispatchSource.makeReadSource(fileDescriptor: try client.fileDescriptor(), queue: queue)
        source.setEventHandler { [weak self] in self?.receive() }
        self.source = source
        source.resume()
        _ = try client.joinSession(client.defaultSession())
        try request("_DtActDtexecID", ("messageID", .bytes(Array(procid.utf8)))) { [weak self] isHandled in
            if !isHandled { self?.lose() }
        }
    }

    /// Tells the caller, once, how it ended. `answered` runs when it knows.
    func finish(_ outcome: Outcome, answered: @escaping () -> Void = {}) {
        guard !isDone, source != nil else { return }
        isDone = true
        do {
            try request("_DtActDtexecDone", ("integer", .int(outcome.rawValue))) { [weak self] isHandled in
                if isHandled { answered() } else { self?.lose() }
            }
        } catch { lose() }
    }

    func close() {
        guard let source else { return }
        source.cancel()
        self.source = nil
        _ = try? client.quitSession(client.defaultSession())
        _ = try? client.close()
    }

    private func lose() {
        guard source != nil else { return }
        close()
        onLost?()
    }

    private func request(_ operation: String, _ last: (type: String, value: TtArg.Value),
                         _ answer: @escaping (_ isHandled: Bool) -> Void) throws {
        let message = try client.createMessage()
        message.setAddress(.handler)
        message.setClass(.request)
        message.setScope(.session)
        try message.setHandler(procid: caller.procid)
        message.setOp(operation)
        message.addArg(.in, "integer", value: .int(caller.invocation))
        message.addArg(.in, "integer", value: .int(caller.child))
        message.addArg(.in, last.type, value: last.value)
        message.addCallback { message, _ in
            guard message.state.isFinal else { return .processed }
            let isHandled = message.state == .handled
            message.destroy()
            answer(isHandled)
            return .processed
        }
        try message.send()
    }

    private func receive() {
        do {
            while source != nil, let message = try client.receive() {
                // Nobody has anything to ask here.
                if message.messageClass == .request, message.state == .sent { _ = try? message.reject() }
                message.destroy()
            }
        } catch { lose() }
    }
}
