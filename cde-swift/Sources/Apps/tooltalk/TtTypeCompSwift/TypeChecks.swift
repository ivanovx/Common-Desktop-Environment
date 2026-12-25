// `_Tt_types_table::check_semantics` and the pretty printers of
// `_Tt_ptype`, `_Tt_otype` and `_Tt_signature`.

import Foundation
import ToolTalkCore
import ToolTalkTools

enum Signatures {
    /// `_Tt_signature::is_same_method`: same op, arguments (modes and
    /// types, no "ALL" wildcard) and contexts.
    static func sameMethod(_ a: TtSignature, _ b: TtSignature) -> Bool {
        guard a.op.orEmpty == b.op.orEmpty else { return false }
        let mine = a.args ?? [], theirs = b.args ?? []
        if mine.isEmpty { return theirs.isEmpty }
        guard mine.count == theirs.count else { return false }
        for (x, y) in zip(mine, theirs) {
            if x.mode != y.mode && x.mode != .undefined { return false }
            if x.type.orEmpty != y.type.orEmpty || x.type == "ALL" || y.type == "ALL" { return false }
            if x.mode != y.mode { return false }
        }
        let slots = (a.contexts ?? []).map(\.orEmpty)
        if slots.isEmpty { return true }
        return slots == (b.contexts ?? []).map(\.orEmpty)
    }

    /// `_Tt_signature::operator==`.
    static func equal(_ a: TtSignature, _ b: TtSignature) -> Bool {
        guard a.otid.orEmpty == b.otid.orEmpty, a.category == b.category else { return false }
        if a.otid.isEmptyTt, a.scope != b.scope { return false }
        if a.messageClass != .undefined, a.messageClass != b.messageClass { return false }
        return sameMethod(a, b)
    }

    static func scopeWord(_ scope: TtScope) -> String {
        switch scope {
        case .file: return "file"
        case .session: return "session"
        case .fileInSession: return "file_in_session"
        default: return ""
        }
    }

    /// `_Tt_signature::pretty_print`.
    static func text(_ s: TtSignature) -> String {
        let isOtypeSignature = !s.otid.isEmptyTt
        var line = isOtypeSignature ? "" : scopeWord(s.scope)
        let args = (s.args ?? []).map { arg -> String in
            let mode: String
            switch arg.mode {
            case .in: mode = "in"
            case .out: mode = "out"
            case .inout: mode = "inout"
            default: mode = ""
            }
            return "\(mode) \(arg.type.orEmpty) \(arg.name.orEmpty)"
        }
        line += " \(s.op.orEmpty)(\(args.joined(separator: ", ")))"
        let contexts = (s.contexts ?? []).map(\.orEmpty)
        if !contexts.isEmpty { line += " context(\(contexts.joined(separator: ", ")))" }
        if isOtypeSignature {
            line += " => \(s.ptid.orEmpty) \(scopeWord(s.scope))"
        } else if !s.reliability.isEmpty || s.opnum != -1 {
            line += " =>"
        }
        if s.reliability.contains(.start) { line += " start" }
        if s.reliability.contains(.queue) { line += " queue" }
        if s.opnum != -1 { line += " opnum=\(s.opnum)" }
        if isOtypeSignature, !s.superOtid.isEmptyTt { line += " from \(s.superOtid.orEmpty)" }
        return line + ";\n"
    }

    /// `_Tt_signature::pretty_print_` for one category of a list.
    static func section(_ list: [TtSignature]?, _ category: TtCategory, skipOtypeSignatures: Bool) -> String {
        let chosen = (list ?? []).filter { $0.category == category && !(skipOtypeSignatures && !$0.otid.isEmptyTt) }
        guard !chosen.isEmpty else { return "" }
        let header: String
        switch category {
        case .handle: header = "handle:\n"
        case .handlePush: header = "handle_push:\n"
        case .handleRotate: header = "handle_rotate:\n"
        default: header = "observe:\n"
        }
        return header + chosen.map { "\t" + text($0) }.joined()
    }
}

enum TypePrinter {
    static func text(_ p: TtPtype) -> String {
        var s = "ptype \(p.ptid.orEmpty) {\n"
        for prop in p.properties ?? [] {
            let name = prop.name.orEmpty, value = prop.value.orEmpty
            if name == "start" {
                s += "\(name)   \"\(value)" + (value.hasSuffix("\"") ? "" : "\"") + ";\n"
            } else {
                s += "\(name)   \(value);\n"
            }
        }
        for category in [TtCategory.handle, .handlePush, .handleRotate] {
            s += Signatures.section(p.handleSignatures, category, skipOtypeSignatures: true)
        }
        s += Signatures.section(p.observeSignatures, .observe, skipOtypeSignatures: true)
        return s + "};\n"
    }

    static func text(_ o: TtOtype) -> String {
        var s = "otype \(o.otid.orEmpty)"
        let ancestors = (o.ancestors ?? []).map(\.orEmpty)
        if !ancestors.isEmpty { s += " :" + ancestors.map { " " + $0 }.joined() }
        s += " {\n"
        for category in [TtCategory.handle, .handlePush, .handleRotate] {
            s += Signatures.section(o.handleSignatures, category, skipOtypeSignatures: false)
        }
        s += Signatures.section(o.observeSignatures, .observe, skipOtypeSignatures: false)
        return s + "};\n"
    }

    /// `_Tt_typedb::pretty_print`: ptypes, then otypes.
    static func text(_ db: TtTypeDatabase) -> String {
        db.ptypeOrder.map { text(db.ptypes[$0]!) + "\n" }.joined()
            + db.otypeOrder.map { text(db.otypes[$0]!) + "\n" }.joined()
    }
}

/// The semantic checks of `_Tt_types_table`. Otype signatures naming a
/// ptype are copied into that ptype, as the C compiler does.
struct TypeChecker {
    var ptypes: [TtPtype]
    var otypes: [TtOtype]
    private var visit: [String: Int] = [:]

    init(ptypes: [TtPtype], otypes: [TtOtype]) {
        self.ptypes = ptypes
        self.otypes = otypes
    }

    private func ptypeIndex(_ id: String) -> Int? { ptypes.firstIndex { $0.ptid.orEmpty == id } }
    private func otypeIndex(_ id: String) -> Int? { otypes.firstIndex { $0.otid.orEmpty == id } }

    /// Returns false on a semantic error.
    mutating func check() -> Bool {
        var ok = true
        for index in otypes.indices where !checkOtype(index) { ok = false }
        if !checkPtypes() { ok = false }
        for index in otypes.indices { otypes[index].visit = -1 }
        return ok
    }

    /// `append_osig` / `append_hsig`: no duplicates.
    private mutating func append(_ s: TtSignature, toPtype index: Int, handler: Bool) {
        if handler {
            if ptypes[index].handleSignatures?.contains(where: { Signatures.equal($0, s) }) == true { return }
            ptypes[index].handleSignatures = (ptypes[index].handleSignatures ?? []) + [s]
        } else {
            if ptypes[index].observeSignatures?.contains(where: { Signatures.equal($0, s) }) == true { return }
            ptypes[index].observeSignatures = (ptypes[index].observeSignatures ?? []) + [s]
        }
    }

    private mutating func checkOtype(_ index: Int) -> Bool {
        let otid = otypes[index].otid.orEmpty
        switch visit[otid] ?? 0 {
        case -1: return true
        case 1:
            ToolLog.error("otype inheritance cycle involving \(otid)")
            return false
        default: break
        }
        visit[otid] = 1
        var ok = true
        let ancestors = (otypes[index].ancestors ?? []).map(\.orEmpty)
        for ancestor in ancestors {
            if let parent = otypeIndex(ancestor) {
                if !checkOtype(parent) { ok = false }
            } else {
                ToolLog.error("ancestor \(ancestor) of otype \(otid) does not exist")
                ok = false
            }
        }
        for handles in [false, true] {
            let count = (handles ? otypes[index].handleSignatures : otypes[index].observeSignatures)?.count ?? 0
            for position in 0..<count {
                var s = (handles ? otypes[index].handleSignatures! : otypes[index].observeSignatures!)[position]
                let ptid = s.ptid.orEmpty
                if !ptid.isEmpty {
                    if let p = ptypeIndex(ptid) {
                        append(s, toPtype: p, handler: handles)
                    } else {
                        ToolLog.error("ptype \(ptid) does not exist, but was named as implementorby otype \(otid)")
                        out(Signatures.text(s), newline: false)
                        ok = false
                    }
                }
                let superOtid = s.superOtid.orEmpty
                if !superOtid.isEmpty, ancestors.contains(superOtid) {
                    if !checkSuper(&s, of: otid, super: superOtid, handles: handles) { ok = false }
                    if handles { otypes[index].handleSignatures![position] = s }
                    else { otypes[index].observeSignatures![position] = s }
                }
                if handles {
                    let all = otypes[index].handleSignatures!
                    for other in all[(position + 1)...] where Signatures.sameMethod(s, other) && ptid == other.ptid.orEmpty {
                        ToolLog.error("multiple handlers defined in otype \(otid)")
                        out(Signatures.text(s) + Signatures.text(other), newline: false)
                    }
                }
            }
        }
        visit[otid] = -1
        return ok
    }

    /// `check_super_sig`: an inherited signature must exist in the parent;
    /// one without a ptype takes the parent's implementation.
    private mutating func checkSuper(_ s: inout TtSignature, of otid: String, super superOtid: String, handles: Bool) -> Bool {
        guard let parent = otypeIndex(superOtid) else { return false }
        let list = (handles ? otypes[parent].handleSignatures : otypes[parent].observeSignatures) ?? []
        guard let superSignature = list.first(where: { Signatures.sameMethod(s, $0) }) else {
            ToolLog.error("inherited signature in otype \(otid) does not exist in parent")
            out(Signatures.text(s), newline: false)
            return false
        }
        if s.ptid.isEmptyTt {
            guard let p = ptypeIndex(superSignature.ptid.orEmpty) else { return false }
            s.scope = superSignature.scope
            s.messageClass = superSignature.messageClass
            s.op = superSignature.op
            s.reliability = superSignature.reliability
            s.opnum = superSignature.opnum
            s.ptid = superSignature.ptid
            var copy = superSignature
            copy.otid = otid
            copy.superOtid = superOtid
            append(copy, toPtype: p, handler: handles)
        }
        return true
    }

    private func checkPtypes() -> Bool {
        var ok = true
        for (i, p) in ptypes.enumerated() {
            let handlers = p.handleSignatures ?? []
            for (a, s1) in handlers.enumerated() {
                for s2 in handlers[(a + 1)...] where Signatures.equal(s1, s2) {
                    out("\(ToolLog.prefix)indistinguishable signatures found for ptype \(p.ptid.orEmpty) -")
                    out(Signatures.text(s1) + Signatures.text(s2), newline: false)
                    ok = false
                }
            }
            for q in ptypes[(i + 1)...] {
                for s1 in handlers {
                    for s2 in q.handleSignatures ?? [] where Signatures.equal(s1, s2) {
                        ToolLog.error("two ptypes, \(p.ptid.orEmpty) and \(q.ptid.orEmpty), with the same handler")
                        out(Signatures.text(s1), newline: false)
                    }
                }
            }
        }
        return ok
    }

    var database: TtTypeDatabase {
        var db = TtTypeDatabase()
        for p in ptypes { db.insert(p) }
        for o in otypes { db.insert(o) }
        return db
    }
}
