import Foundation
import ToolTalkCore

/// Message tracing (`ttsession -t`, SIGUSR1, the Session_Trace request).
/// A trace script is a line of filters: `> file`, `>> file`, `follow`,
/// `ops a b`, `states ...`, `classes ...`, `functions ...`.
public final class SessionTrace: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = false
    private var sink = FileHandle.standardError
    private var ops: Set<String> = []
    private var states: Set<String> = []
    private var classes: Set<String> = []

    public init() {}

    public var isOn: Bool { lock.lock(); defer { lock.unlock() }; return enabled }

    public func set(_ on: Bool) { lock.lock(); enabled = on; lock.unlock() }
    public func toggle() { lock.lock(); enabled.toggle(); lock.unlock() }

    /// Applies a script, or the script in a file when `text` names one.
    public func configure(_ text: String) {
        var script = text
        if text.hasPrefix("/"), let data = FileManager.default.contents(atPath: text) {
            script = String(decoding: data, as: UTF8.self)
        }
        lock.lock(); defer { lock.unlock() }
        ops = []; states = []; classes = []
        enabled = script.trimmingCharacters(in: .whitespacesAndNewlines) != "off"
        for line in script.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
            let body = line.prefix { $0 != "#" }
            var words = body.replacingOccurrences(of: ">", with: " > ")
                .replacingOccurrences(of: ">  >", with: ">>").split(separator: " ").map(String.init)
            guard let verb = words.first else { continue }
            words.removeFirst()
            switch verb {
            case ">", ">>":
                guard let path = words.first else { continue }
                if verb == ">" || !FileManager.default.fileExists(atPath: path) {
                    _ = FileManager.default.createFile(atPath: path, contents: nil,
                                                       attributes: [.posixPermissions: 0o600])
                }
                if let handle = FileHandle(forWritingAtPath: path) {
                    _ = try? handle.seekToEnd()
                    sink = handle
                }
            case "ops": ops.formUnion(words)
            case "states": states.formUnion(words)
            case "classes": classes.formUnion(words)
            default: break
            }
        }
    }

    func record(_ event: @autoclosure () -> String, _ m: ServerMessage) {
        lock.lock(); defer { lock.unlock() }
        guard enabled else { return }
        func passes(_ filter: Set<String>, _ value: String) -> Bool {
            filter.isEmpty || filter.contains("all") || filter.contains(value)
                || filter.contains(where: { $0.hasSuffix("*") && value.hasPrefix($0.dropLast()) })
        }
        guard passes(ops, m.op.orEmpty), passes(states, m.currentState.description),
              passes(classes, m.messageClass.description) else { return }
        var text = "\(event()) {\n"
        func field(_ name: String, _ value: String?) {
            if let value, !value.isEmpty { text += "\t\(name):\t\(value)\n" }
        }
        field("_id", "\(m.id) \(m.sender?.id ?? "")")
        field("_class", m.messageClass.description)
        field("_state", m.currentState.description)
        field("_scope", m.currentScope.description)
        field("_disposition", m.currentReliability.description)
        field("_paradigm", m.paradigm.description)
        field("_op", m.op)
        for arg in m.args {
            let value: String
            switch arg.value {
            case .int(let v): value = String(v)
            case .bytes(let b): value = "\"\(String(decoding: (b ?? []).prefix(80), as: UTF8.self))\""
            case .unset: value = "-"
            }
            field("_arg", "\(arg.mode) \(arg.type.orEmpty) \(value)")
        }
        field("_file", m.file)
        field("_object", m.object)
        field("_otype", m.otype)
        field("_handler", m.handler?.id)
        field("_handler_ptype", m.currentPtype)
        if m.status != 0 { field("_status", "\(TtStatus(m.status))") }
        field("_status_string", m.statusString)
        text += "}\n"
        sink.write(Data(text.utf8))
    }
}
