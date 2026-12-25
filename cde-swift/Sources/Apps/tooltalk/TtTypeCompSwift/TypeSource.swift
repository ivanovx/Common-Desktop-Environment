// The ptype/otype source language of tt_type_comp: the lexer of
// mp_types_lex.l and the grammar of mp_types_gram.y, with the same
// semantic actions as `_Tt_types_table`.

import Foundation
import ToolTalkCore
import ToolTalkTools

enum Token: Equatable {
    case otype, inherit, from, ptype, perFile, perSession, start, observe, handle, handlePush, handleRotate
    case fileScope, sessionScope, fileInSession, request, notification, void, `in`, out, `inout`, queue, opnum, context
    case colon, semicolon, lcurl, rcurl, infer, lparen, rparen, comma, equal
    case identifier(String), string(String), number(String)
    case end

    static let keywords: [String: Token] = [
        "otype": .otype, "inherit": .inherit, "from": .from, "ptype": .ptype,
        "per_file": .perFile, "per_session": .perSession, "start": .start,
        "observe": .observe, "handle": .handle, "handle_push": .handlePush, "handle_rotate": .handleRotate,
        "file": .fileScope, "session": .sessionScope, "file_in_session": .fileInSession,
        "request": .request, "notification": .notification, "void": .void,
        "in": .in, "out": .out, "inout": .inout, "queue": .queue, "opnum": .opnum, "context": .context,
    ]

    /// The matched text (`yytext`).
    var text: String {
        switch self {
        case .identifier(let s), .string(let s), .number(let s): return s
        default: return Token.keywords.first { $0.value == self }?.key ?? ""
        }
    }
}

/// Lexer over cpp output: tracks `# line "file"` directives like
/// `_Tt_types_table::input` and skips characters no rule matches (lex's
/// default action echoes them to the null `output`).
struct Lexer {
    private let bytes: [UInt8]
    private var at = 0
    private(set) var line = 0
    private(set) var file: String
    private var atLineStart = true

    init(_ bytes: [UInt8], file: String) {
        self.bytes = bytes
        self.file = file
    }

    private mutating func get() -> UInt8? {
        while true {
            if atLineStart {
                atLineStart = false
                line += 1
                while at < bytes.count, bytes[at] == UInt8(ascii: "#") {
                    var end = at
                    while end < bytes.count, bytes[end] != 10 { end += 1 }
                    directive(Array(bytes[(at + 1)..<end]))
                    at = min(end + 1, bytes.count)
                }
            }
            guard at < bytes.count else { return nil }
            let c = bytes[at]
            at += 1
            if c == 10 { atLineStart = true; continue }
            return c
        }
    }

    /// `docppline`.
    private mutating func directive(_ text: [UInt8]) {
        var s = Substring(String(decoding: text, as: UTF8.self))
        s = s.drop { $0 == " " || $0 == "\t" }
        let digits = s.prefix { $0.isNumber }
        let number = Int(digits) ?? 0
        s = s.dropFirst(digits.count).drop { $0 == " " || $0 == "\t" }
        if s.first == "\"", let close = s.dropFirst().firstIndex(of: "\"") {
            file = String(s[s.index(after: s.startIndex)..<close])
        } else {
            file = "<Unknown, preprocessor error.>"
        }
        line = number - 1 // the line after the directive is line `number`
    }

    private func peekByte() -> UInt8? {
        at < bytes.count ? bytes[at] : nil
    }

    mutating func next() -> Token {
        while let c = get() {
            switch c {
            case UInt8(ascii: " "), UInt8(ascii: "\t"):
                continue
            case UInt8(ascii: "/") where peekByte() == UInt8(ascii: "*"):
                _ = get()
                var last: UInt8 = 0
                while let d = get() {
                    if last == UInt8(ascii: "*"), d == UInt8(ascii: "/") { break }
                    last = d
                }
            case UInt8(ascii: "/") where peekByte() == UInt8(ascii: "/"):
                let startLine = line
                while at < bytes.count, bytes[at] != 10 { at += 1 }
                _ = startLine
            case UInt8(ascii: ":"): return .colon
            case UInt8(ascii: ";"): return .semicolon
            case UInt8(ascii: "{"): return .lcurl
            case UInt8(ascii: "}"): return .rcurl
            case UInt8(ascii: "("): return .lparen
            case UInt8(ascii: ")"): return .rparen
            case UInt8(ascii: ","): return .comma
            case UInt8(ascii: "="):
                if peekByte() == UInt8(ascii: ">") { at += 1; return .infer }
                return .equal
            case UInt8(ascii: "\""):
                guard let close = bytes[at...].firstIndex(of: UInt8(ascii: "\"")) else { continue }
                let text = String(decoding: bytes[at..<close], as: UTF8.self)
                for b in bytes[at..<close] where b == 10 { line += 1 }
                at = close + 1
                return .string(text)
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                var end = at
                while end < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[end]) { end += 1 }
                let text = String(decoding: bytes[(at - 1)..<end], as: UTF8.self)
                at = end
                return .number(text)
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"):
                var end = at
                while end < bytes.count, Self.isIdentifierByte(bytes[end]) { end += 1 }
                let text = String(decoding: bytes[(at - 1)..<end], as: UTF8.self)
                at = end
                return Token.keywords[text] ?? .identifier(text)
            default:
                continue
            }
        }
        return .end
    }

    private static func isIdentifierByte(_ b: UInt8) -> Bool {
        switch b {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
            return true
        default:
            return false
        }
    }
}

struct SyntaxError: Error {
    let file: String
    let line: Int
}

/// Recursive descent parser for the yacc grammar. Duplicate type
/// definitions are reported and the first one kept (`insert_ptype`).
struct TypeParser {
    private var lexer: Lexer
    private var token: Token
    private(set) var ptypes: [TtPtype] = []
    private(set) var otypes: [TtOtype] = []
    /// `tmp_otid`: the last otid the grammar saw, which (as in the C
    /// compiler) becomes the super otid of the following otype signatures.
    private var lastOtid = ""

    init(_ bytes: [UInt8], file: String) {
        lexer = Lexer(bytes, file: file)
        token = .end
        token = lexer.next()
    }

    private mutating func advance() { token = lexer.next() }

    private func fail() -> SyntaxError { SyntaxError(file: lexer.file, line: lexer.line) }

    private mutating func expect(_ t: Token) throws {
        guard token == t else { throw fail() }
        advance()
    }

    private mutating func identifier() throws -> String {
        guard case .identifier(let text) = token else { throw fail() }
        advance()
        return text
    }

    // types : type | types type
    mutating func parse() throws {
        repeat {
            switch token {
            case .otype: try otype()
            case .ptype: try ptype()
            default: throw fail()
            }
        } while token != .end
    }

    private mutating func optionalSemicolon() {
        if token == .semicolon { advance() }
    }

    // MARK: ptype

    private mutating func ptype() throws {
        advance()
        var p = TtPtype(ptid: try identifier())
        p.properties = []
        p.observeSignatures = []
        p.handleSignatures = []
        try expect(.lcurl)
        while [.perFile, .perSession, .start].contains(token) {
            let name = token.text
            advance()
            let value: String
            if case .number(let n) = token {
                value = n
                advance()
            } else {
                guard case .string(var s) = token else { throw fail() }
                advance()
                while case .string(let more) = token { s += more; advance() }
                value = s
            }
            try expect(.semicolon)
            p.properties!.append(TtPtypeProperty(name: name, value: value))
        }
        while let category = sectionCategory() {
            advance()
            try expect(.colon)
            var list: [TtSignature] = []
            while [.fileScope, .sessionScope, .fileInSession].contains(token) || token.isIdentifier {
                var s = TtSignature()
                s.scope = .both
                scope(&s)
                s.op = try identifier()
                try args(&s)
                try contexts(&s)
                if token == .infer {
                    advance()
                    disposition(&s)
                    try opnum(&s)
                }
                try expect(.semicolon)
                s.ptid = p.ptid
                list.append(s)
            }
            for i in list.indices { list[i].category = category }
            if category == .observe { p.observeSignatures! += list } else { p.handleSignatures! += list }
        }
        try expect(.rcurl)
        optionalSemicolon()
        if ptypes.contains(where: { $0.ptid == p.ptid }) {
            ToolLog.error("duplicated definitions of ptype \(p.ptid.orEmpty)")
        } else {
            ptypes.append(p)
        }
    }

    private func sectionCategory() -> TtCategory? {
        switch token {
        case .observe: return .observe
        case .handle: return .handle
        case .handlePush: return .handlePush
        case .handleRotate: return .handleRotate
        default: return nil
        }
    }

    private mutating func scope(_ s: inout TtSignature) {
        switch token {
        case .fileScope: s.scope = .file
        case .sessionScope: s.scope = .session
        case .fileInSession: s.scope = .fileInSession
        default: return
        }
        advance()
    }

    // args : '(' [void | argspec {, argspec}] ')'
    private mutating func args(_ s: inout TtSignature) throws {
        try expect(.lparen)
        var list: [TtArg] = []
        if token == .void {
            advance()
        } else if token != .rparen {
            while true {
                let mode: TtMode
                switch token {
                case .in: mode = .in
                case .out: mode = .out
                case .inout: mode = .inout
                default: throw fail()
                }
                advance()
                let type = try identifier()
                let name = try identifier()
                list.append(TtArg(mode: mode, type: type, name: name))
                if token != .comma { break }
                advance()
            }
        }
        try expect(.rparen)
        s.args = list
    }

    // cntxt_opt : [context '(' id {, id} ')'] — kept sorted (append_ordered)
    private mutating func contexts(_ s: inout TtSignature) throws {
        var names: [String] = []
        if token == .context {
            advance()
            try expect(.lparen)
            names.append(try identifier())
            while token == .comma {
                advance()
                names.append(try identifier())
            }
            try expect(.rparen)
        }
        s.contexts = names.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
    }

    private mutating func disposition(_ s: inout TtSignature) {
        if token == .start { s.reliability.insert(.start); advance() }
        if token == .queue { s.reliability.insert(.queue); advance() }
    }

    private mutating func opnum(_ s: inout TtSignature) throws {
        guard token == .opnum else { return }
        advance()
        try expect(.equal)
        guard case .number(let text) = token else { throw fail() }
        s.opnum = Int32(truncatingIfNeeded: Int(text) ?? Int(Int32.max))
        advance()
    }

    // MARK: otype

    private mutating func otid() throws -> String {
        let id = try identifier()
        lastOtid = id
        return id
    }

    private mutating func otype() throws {
        advance()
        var o = TtOtype(otid: try otid())
        var ancestors: [String?] = []
        if token == .colon {
            advance()
            repeat { ancestors.append(try otid()) } while token.isIdentifier
        }
        o.ancestors = ancestors
        o.inherited = []
        o.observeSignatures = []
        o.handleSignatures = []
        try expect(.lcurl)
        while let category = sectionCategory() {
            advance()
            try expect(.colon)
            var list: [TtSignature] = []
            while token.isIdentifier {
                var s = TtSignature()
                s.scope = .both
                s.op = try identifier()
                try args(&s)
                try contexts(&s)
                try expect(.infer)
                if token == .from {
                    advance()
                    _ = try otid()
                } else {
                    s.ptid = try identifier()
                    scope(&s)
                    disposition(&s)
                    try opnum(&s)
                    if token == .from {
                        advance()
                        _ = try otid()
                    }
                }
                try expect(.semicolon)
                s.otid = o.otid
                s.superOtid = lastOtid
                list.append(s)
            }
            for i in list.indices { list[i].category = category }
            if category == .observe { o.observeSignatures! += list } else { o.handleSignatures! += list }
        }
        try expect(.rcurl)
        optionalSemicolon()
        if otypes.contains(where: { $0.otid == o.otid }) {
            ToolLog.error("duplicated definitions of otype \(o.otid.orEmpty)")
        } else {
            otypes.append(o)
        }
    }
}

private extension Token {
    var isIdentifier: Bool {
        if case .identifier = self { return true }
        return false
    }
}
