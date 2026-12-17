// Messages and patterns as text (`_Tt_message::print`, `_Tt_pattern::print`).

import Foundation
import ToolTalkCore

/// Values longer than this many characters are cut (`$TT_ARG_TRACE_WIDTH`).
private let traceWidth: Int = {
    let env = ProcessInfo.processInfo.environment
    return (env["TT_ARG_TRACE_WIDTH"] ?? env["_SUN_TT_ARG_TRACE_WIDTH"]).flatMap { Int($0) } ?? 40
}()

/// Quoted, with control characters and odd bytes escaped.
private func quoted(_ bytes: [UInt8]?) -> String {
    guard let bytes else { return "(null)" }
    var text = ""
    let shown = traceWidth >= 0 ? bytes.prefix(traceWidth) : bytes[...]
    for byte in shown {
        switch byte {
        case 0x22: text += "\\\""
        case 0x5c: text += "\\\\"
        case 0x0a: text += "\\n"
        case 0x09: text += "\\t"
        case 0x0d: text += "\\r"
        case 0x20..<0x7f: text.unicodeScalars.append(Unicode.Scalar(byte))
        default: text += "\\" + String(repeating: "0", count: max(0, 3 - String(byte, radix: 8).count)) + String(byte, radix: 8)
        }
    }
    return "\"\(text)\"" + (shown.count < bytes.count ? "..." : "")
}

private func line(_ arg: TtArg) -> String {
    let value: String
    if let name = arg.name, !name.isEmpty { value = "<\(name)>" } else {
        switch arg.value {
        case .int(let number): value = String(number)
        case .bytes(let bytes): value = quoted(bytes)
        case .unset: value = "(null)"
        }
    }
    return "\(arg.mode) \(arg.type.orEmpty): \(value)\n"
}

private func line(_ procid: TtProcID) -> String {
    "\(procid.id.orEmpty) [\(procid.pid)\(procid.hostAddress.isEmptyTt ? "" : "@" + procid.hostAddress.orEmpty)]\n"
}

public extension TtClientMessage {
    /// `tt_message_print`.
    var printed: String {
        client.locked {
            var text = "\(state) \(paradigm) \(messageClass) (\(reliability) in \(scope)): \(status) == \(TtStatus(status))\n"
            func field(_ label: String, _ value: String?) {
                if let value, !value.isEmpty { text += "\(label)\(value)\n" }
            }
            text += "id:\t\t\(apiID)\nop:\t\t\(op.orEmpty)\n"
            if !args.isEmpty { text += "args:\n" + args.map { "\t" + line($0) }.joined() }
            if !contexts.isEmpty {
                text += "contexts:\n"
                for c in contexts { text += "\t\(c.slotName.orEmpty): " + (c.value.map { line($0) } ?? "\n") }
            }
            field("status_string:\t", statusString)
            field("session:\t", session?.address)
            field("file:\t\t", localFile)
            field("object:\t\t", object)
            field("otype:\t\t", otype)
            if let sender { text += "sender:\t\t[\(uid)/\(gid)] " + line(sender) }
            field("sender_ptype:\t", senderPtype)
            field("pattern:\t", patternID)
            if opnum != -1 { text += "opnum:\t\t\(opnum)\n" }
            if let handler { text += "handler:\t" + line(handler) }
            field("handler_ptype:\t", handlerPtype)
            for (label, list) in [("accepters", accepters), ("rejecters", rejecters), ("abstainers", abstainers)]
            where !list.isEmpty {
                text += "\(label):\n" + list.map { "\t" + line($0) }.joined()
            }
            return text
        }
    }
}

public extension TtClientPattern {
    /// `tt_pattern_print`.
    var printed: String {
        let p = record
        var text = "id:\t\t\(id)\ncategory:\t\(p.category.rawValue == 5 ? "TT_CATEGORY_LAST" : p.category.description)\n"
        func mask<E: TtEnumeration>(_ label: String, _ bits: Int32, _ last: Int32, _ type: E.Type) {
            guard bits != 0 else { return }
            let names = (0...last).filter { bits & (1 << $0) != 0 }.compactMap { E(rawValue: $0)?.description }
            text += label + names.map { $0 + " " }.joined() + "\n"
        }
        func list(_ label: String, _ values: [String?]?) {
            guard let values, !values.isEmpty else { return }
            text += label + values.map { $0.orEmpty + " " }.joined() + "\n"
        }
        mask("classes:\t", p.classes, 3, TtClass.self)
        mask("states:\t\t", p.states, 9, TtState.self)
        mask("addresses:\t", p.paradigms, 3, TtAddress.self)
        mask("scopes:\t\t", p.scopes, 4, TtScope.self)
        list("files:\t\t", p.files)
        list("sessions:\t", p.sessions)
        list("ops:\t\t", p.ops)
        if let args = p.args, !args.isEmpty { text += "args:\n" + args.map { "\t" + line($0) }.joined() }
        if let contexts = p.contexts, !contexts.isEmpty {
            text += "contexts:\n"
            for c in contexts {
                text += "\t\(c.slotName.orEmpty):\n" + (c.values ?? []).map { "\t\t" + line($0) }.joined()
            }
        }
        list("opnums:\t", p.opnums?.map { String($0) })
        list("otypes:\t", p.otypes)
        list("senders:\t", p.senders)
        list("handlers:\t", p.handlers)
        list("sender_ptypes:\t", p.senderPtypes)
        list("handler_ptypes:\t", p.handlerPtypes)
        return text
    }
}
