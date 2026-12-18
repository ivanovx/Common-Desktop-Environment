// Client side tracing driven by `$TT_TRACE_SCRIPT` (lib/util/tt_trace*.C),
// which `tttrace command ...` sets for the traced program. The script is
// either inline ("version 1; > /tmp/fifo; states all") or the path of a
// tttracefile(4). Messages are traced as they are sent, received and
// updated; API call tracing ("functions") is not implemented.

import Foundation
import ToolTalkCore

public final class ClientTrace: @unchecked Sendable {
    public static let shared = ClientTrace(script: ProcessInfo.processInfo.environment["TT_TRACE_SCRIPT"])

    private let lock = NSLock()
    private var sink: FileHandle?
    private var states: Set<String> = []
    private var allAttributes = false
    private(set) public var follow = false

    init(script: String?) {
        guard var text = script, !text.isEmpty else { return }
        if text.hasPrefix("/") || text.hasPrefix(".") {
            guard let data = FileManager.default.contents(atPath: text) else { return }
            text = String(decoding: data, as: UTF8.self)
        }
        var output: (path: String, append: Bool)?
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
            let body = line.prefix { $0 != "#" }
                .replacingOccurrences(of: ">>", with: " >> ").replacingOccurrences(of: ">", with: " > ")
                .replacingOccurrences(of: " >  > ", with: " >> ")
            let words = body.split(separator: " ").map(String.init)
            guard let verb = words.first else { continue }
            let rest = Array(words.dropFirst())
            switch verb {
            case ">", ">>": if let path = rest.first { output = (path, verb == ">>") }
            case "states": states = Set(rest)
            case "attributes": allAttributes = rest.contains("all")
            case "follow": follow = rest.first != "off"
            default: break
            }
        }
        if states.contains("none") { return }
        if let output {
            if !output.append || !FileManager.default.fileExists(atPath: output.path) {
                if FileManager.default.fileExists(atPath: output.path) {
                    var info = stat()
                    // A FIFO from tttrace must not be truncated or replaced.
                    if stat(output.path, &info) == 0, (info.st_mode & S_IFMT) != S_IFIFO {
                        _ = FileManager.default.createFile(atPath: output.path, contents: nil)
                    }
                } else {
                    _ = FileManager.default.createFile(atPath: output.path, contents: nil,
                                                       attributes: [.posixPermissions: 0o600])
                }
            }
            sink = FileHandle(forWritingAtPath: output.path)
            _ = try? sink?.seekToEnd()
        } else {
            sink = FileHandle.standardError
        }
    }

    public var isOn: Bool { sink != nil }

    /// Writes one traced event about `m` ("tt_message_send", ...).
    func record(_ event: String, _ m: TtMessage) {
        guard let sink else { return }
        if !states.isEmpty, !states.contains("all"), !states.contains(m.state.description),
           !states.contains(m.state.description.replacingOccurrences(of: "TT_", with: "")) { return }
        var text = "[\(getpid())] \(event): \(m.state) \(m.messageClass) \(m.paradigm) \(m.op.orEmpty)"
        if allAttributes {
            text += " {\n"
            func field(_ name: String, _ value: String?) {
                if let value, !value.isEmpty { text += "\t\(name):\t\(value)\n" }
            }
            field("id", "\(m.id) \(m.sender?.id ?? "")")
            field("scope", m.scope.description)
            field("disposition", m.reliability.description)
            field("session", m.session?.id)
            field("file", m.file)
            field("object", m.object)
            field("otype", m.otype)
            field("handler", m.handler?.id)
            field("handler_ptype", m.handlerPtype)
            for arg in m.args {
                let value: String
                switch arg.value {
                case .int(let v): value = String(v)
                case .bytes(let b): value = "\"\(String(decoding: (b ?? []).prefix(80), as: UTF8.self))\""
                case .unset: value = "-"
                }
                field("arg", "\(arg.mode) \(arg.type.orEmpty) \(value)")
            }
            if m.status != 0 { field("status", "\(TtStatus(m.status))") }
            text += "}"
        }
        lock.lock()
        sink.write(Data((text + "\n").utf8))
        lock.unlock()
    }
}
