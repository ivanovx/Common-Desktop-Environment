// The session manager's ToolTalk side (C SmCommun.c StartMsgServer,
// handleSessionMgrRequest, ProcessSaveSessionMessage), on the Swift
// ToolTalk client of libs/tt-swift.
//
// It handles the session requests other programs send (dtaction, the
// panel, dtstyle): Display_Lock, XSession_Exit, Resources_Reload and
// Save_Session, and announces saves with DtActivity_Beginning/_Began.
// tt_open starts ttsession for the display when none runs, as with C.

import Dispatch
import Foundation
import ToolTalkSwift

enum SessionRequest {
    case lockDisplay
    /// The reply waits for the outcome: `finish(true)` once the session
    /// ends, `finish(false)` when the logout was cancelled.
    case exitSession(finish: (Bool) -> Void)
    case reloadResources
    case saveSession(SaveRequest)
}

/// The arguments of Save_Session (vtype names as in C).
struct SaveRequest: Equatable {
    /// SmSaveGlobal 0, SmSaveLocal 1, SmSaveBoth 2.
    var saveType: Int32
    var shutdown = false
    /// SmInteractStyleNone 0, Errors 1, Any 2.
    var interactStyle: Int32 = 2
    var fast = false
    var global = true
    var numSessionsBackedup: Int?

    /// nil when save_type is missing or unknown; C posts an error dialog.
    init?(arguments: [(type: String, value: String)]) {
        var type: Int32?
        for (name, value) in arguments {
            switch name {
            case "save_type":
                switch value {
                case "Local": type = 1
                case "Global": type = 0
                case "Both": type = 2
                default: return nil
                }
            case "shutdown": shutdown = value == "True" ? true : value == "False" ? false : shutdown
            case "interact_style":
                if value == "None" { interactStyle = 0 } else if value == "Errors" { interactStyle = 1 }
            case "fast": fast = value == "True" ? true : value == "False" ? false : fast
            case "global": global = value == "True" ? true : value == "False" ? false : global
            case "num_sessions_backedup":
                if let count = Int(value), count > 0 { numSessionsBackedup = count }
            default:
                fputs("dtsession-swift: Save_Session has the unknown argument '\(name)'\n", stderr)
            }
        }
        guard let type else { return nil }
        saveType = type
    }
}

final class SessionMessaging {
    static let operations = ["Display_Lock", "XSession_Exit", "Resources_Reload", "Save_Session"]

    private let client = ToolTalkClient.shared
    private let queue = DispatchQueue(label: "dtsession-swift.tooltalk")
    private var source: DispatchSourceRead?
    private var pattern: TtClientPattern?
    private let handler: (SessionRequest) -> Void
    /// False when ToolTalk could not be reached (C smGD.bmsDead).
    private(set) var isConnected = false

    init(handler: @escaping (SessionRequest) -> Void) {
        self.handler = handler
    }

    /// `StartMsgServer`: opens a procid in the display's session and
    /// registers the handler pattern for the session requests.
    func start() {
        queue.sync {
            do {
                _ = try client.open()
                let fd = try client.fileDescriptor()
                let pattern = try client.createPattern()
                pattern.setCategory(.handle)
                pattern.add(class: .request)
                pattern.add(scope: .session)
                try pattern.add(session: try client.defaultSession())
                for op in Self.operations { pattern.add(op: op) }
                pattern.addCallback { [weak self] message, _ in
                    self?.handle(message) ?? .proceed
                }
                let status = try pattern.register()
                guard status == .ok else { throw status }
                self.pattern = pattern

                let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
                source.setEventHandler { [weak self] in self?.receive() }
                self.source = source
                source.resume()
                isConnected = true
            } catch let status as TtStatus {
                fputs("dtsession-swift: could not connect to the ToolTalk message server: \(status.message)\n", stderr)
            } catch {
                fputs("dtsession-swift: could not connect to the ToolTalk message server: \(error)\n", stderr)
            }
        }
    }

    private func receive() {
        do {
            // Callbacks handle the session requests; whatever else arrives
            // is not ours and goes back.
            while let message = try client.receive() {
                if message.messageClass == .request && message.state == .sent {
                    _ = try? message.reject()
                }
                message.destroy()
            }
        } catch {
            fputs("dtsession-swift: ToolTalk connection lost: \(error)\n", stderr)
            source?.cancel()
            source = nil
            isConnected = false
        }
    }

    /// `handleSessionMgrRequest`.
    private func handle(_ message: TtClientMessage) -> TtCallbackAction {
        // A reply to something we sent.
        guard message.state == .sent, let op = message.op else { return .proceed }
        switch op {
        case "Display_Lock":
            handler(.lockDisplay)
        case "XSession_Exit":
            let lock = NSLock()
            var answered = false
            handler(.exitSession(finish: { [queue] ended in
                lock.lock()
                defer { lock.unlock() }
                guard !answered else { return }
                answered = true
                queue.async {
                    _ = ended ? try? message.reply() : try? message.fail()
                    message.destroy()
                }
            }))
            return .processed
        case "Resources_Reload":
            handler(.reloadResources)
        case "Save_Session":
            let arguments: [(type: String, value: String)] = (0..<message.args.count).compactMap { index in
                guard let arg = try? message.arg(index), let type = arg.type,
                      case .bytes(let bytes?) = arg.value else { return nil }
                return (type, String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self))
            }
            if let request = SaveRequest(arguments: arguments) {
                handler(.saveSession(request))
            } else {
                fputs("dtsession-swift: Save_Session without a valid save_type; nothing saved\n", stderr)
            }
        default:
            return .proceed
        }
        _ = try? message.reply()
        message.destroy()
        return .processed
    }

    /// DtActivity_Beginning / DtActivity_Began notices around a save.
    func announce(_ op: String) {
        queue.async { [client] in
            guard self.isConnected, let message = try? client.createMessage(.notice, scope: .session, op: op) else { return }
            _ = try? message.send()
            message.destroy()
        }
    }

    func stop() {
        queue.sync {
            source?.cancel()
            source = nil
            _ = try? pattern?.destroy()
            pattern = nil
            if isConnected { try? client.close() }
            isConnected = false
        }
    }
}
