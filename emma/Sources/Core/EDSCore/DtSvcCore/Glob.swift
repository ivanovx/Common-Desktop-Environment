// The patterns of NAME_PATTERN and PATH_PATTERN: `*`, `?` and `[a-z]`.
// As in DtSvc (`_DtShellMatch`), `*` also matches "/".

struct Glob: Equatable, Sendable {
    private enum Token: Equatable { case literal(UInt8), any, star, set([ClosedRange<UInt8>], negated: Bool) }
    private let tokens: [Token]
    let source: String

    init(_ pattern: String) {
        source = pattern
        let bytes = Array(pattern.utf8)
        var tokens: [Token] = [], i = 0
        while i < bytes.count {
            switch bytes[i] {
            case UInt8(ascii: "*"):
                if tokens.last != .star { tokens.append(.star) }
            case UInt8(ascii: "?"): tokens.append(.any)
            case UInt8(ascii: "["):
                if let (set, end) = Self.set(bytes, from: i + 1) {
                    tokens.append(set)
                    i = end
                } else {
                    tokens.append(.literal(bytes[i]))
                }
            default: tokens.append(.literal(bytes[i]))
            }
            i += 1
        }
        self.tokens = tokens
    }

    private static func set(_ bytes: [UInt8], from start: Int) -> (Token, Int)? {
        var i = start, ranges: [ClosedRange<UInt8>] = []
        let negated = i < bytes.count && (bytes[i] == UInt8(ascii: "!") || bytes[i] == UInt8(ascii: "^"))
        if negated { i += 1 }
        let first = i
        while i < bytes.count {
            if bytes[i] == UInt8(ascii: "]"), i > first { return (.set(ranges, negated: negated), i) }
            if i + 2 < bytes.count, bytes[i + 1] == UInt8(ascii: "-"), bytes[i + 2] != UInt8(ascii: "]") {
                if bytes[i] <= bytes[i + 2] { ranges.append(bytes[i]...bytes[i + 2]) }
                i += 3
            } else {
                ranges.append(bytes[i]...bytes[i])
                i += 1
            }
        }
        return nil
    }

    static func isSpecial(_ text: some StringProtocol) -> Bool { text.contains { $0 == "*" || $0 == "?" || $0 == "[" } }

    /// A UTF-8 character counts as one for `?` and `[…]`.
    func matches(_ text: some StringProtocol) -> Bool {
        let bytes = Array(text.utf8)
        func next(_ i: Int) -> Int {
            var i = i + 1
            while i < bytes.count, bytes[i] & 0xC0 == 0x80 { i += 1 }
            return i
        }
        var t = 0, i = 0, starToken = -1, starText = 0
        while i < bytes.count {
            var after: Int?
            if t < tokens.count {
                switch tokens[t] {
                case .star:
                    starToken = t
                    starText = i
                    t += 1
                    continue
                case .any: after = next(i)
                case .literal(let byte): after = byte == bytes[i] ? i + 1 : nil
                case .set(let ranges, let negated):
                    after = ranges.contains { $0.contains(bytes[i]) } != negated ? next(i) : nil
                }
            }
            if let after {
                t += 1
                i = after
            } else if starToken >= 0 {
                starText += 1
                i = starText
                t = starToken + 1
            } else {
                return false
            }
        }
        return tokens[t...].allSatisfy { $0 == .star }
    }

    // MARK: how specific a pattern is (`check_pattern`)

    private static func isLiteral(_ token: Token) -> Bool { if case .literal = token { true } else { false } }

    /// Characters before the first special one.
    var front: Int { tokens.prefix(while: Self.isLiteral).count }
    var literals: Int { tokens.filter(Self.isLiteral).count }
    var vagueness: Int {
        tokens.reduce(0) { sum, token in
            switch token {
            case .star: sum + 100
            case .set: sum + 10
            case .any: sum + 1
            case .literal: sum
            }
        }
    }
}
