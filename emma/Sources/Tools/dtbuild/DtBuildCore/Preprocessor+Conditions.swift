import Foundation

extension Preprocessor {
    // MARK: #if expressions (eval.c)

    enum Token: Equatable {
        case eof, value(Int32), lparen, rparen
        case pipePipe, ampAmp, eqEq, bangEq, ltEq, gtEq, ltLt, gtGt
        case ques, colon, pipe, caret, amp, lt, gt, plus, minus, star, slash, pct, bang, tilde

        var isValue: Bool { if case .value = self { return true }; return false }
        var value: Int32 { if case .value(let v) = self { return v }; return 0 }
        var isUnary: Bool { [.bang, .tilde, .minus, .plus].contains(self) }
        var isOperator: Bool {
            switch self {
            case .eof, .value, .lparen, .rparen: return false
            default: return true
            }
        }
        var isBinary: Bool {
            switch self {
            case .eof, .value, .lparen, .rparen, .colon, .ques, .bang, .tilde: return false
            default: return true
            }
        }
        var precedence: Int {
            switch self {
            case .bang, .tilde: return -1
            case .star, .slash, .pct: return 0
            case .plus, .minus: return 1
            case .ltLt, .gtGt: return 2
            case .lt, .ltEq, .gt, .gtEq: return 3
            case .eqEq, .bangEq: return 4
            case .amp: return 5
            case .caret: return 6
            case .pipe: return 7
            case .ampAmp: return 8
            case .pipePipe: return 9
            default: return 10
            }
        }
    }

    static let twoCharTokens: [(UInt8, UInt8, Token)] = [
        (0x7C, 0x7C, .pipePipe), (0x26, 0x26, .ampAmp), (0x3D, 0x3D, .eqEq),
        (0x21, 0x3D, .bangEq), (0x3C, 0x3D, .ltEq), (0x3E, 0x3D, .gtEq),
        (0x3C, 0x3C, .ltLt), (0x3E, 0x3E, .gtGt),
    ]
    private static let oneCharTokens: [UInt8: Token] = [
        0x3F: .ques, 0x3A: .colon, 0x7C: .pipe, 0x5E: .caret, 0x26: .amp,
        0x3C: .lt, 0x3E: .gt, 0x2B: .plus, 0x2D: .minus, 0x2A: .star,
        0x2F: .slash, 0x25: .pct, 0x21: .bang, 0x7E: .tilde, 0x28: .lparen, 0x29: .rparen,
    ]

    func evaluate(_ expr: [UInt8]) -> Bool {
        tokens = []
        var pos = 0
        while pos < expr.count {
            while pos < expr.count && isWS(expr[pos]) { pos += 1 }
            if pos >= expr.count { break }
            if isAlnum(expr[pos]) {
                let start = pos
                while pos < expr.count && isAlnum(expr[pos]) { pos += 1 }
                token(.value(wordValue(Array(expr[start..<pos]))))
                continue
            }
            let next: UInt8 = pos + 1 < expr.count ? expr[pos + 1] : 0
            if let t = Self.twoCharTokens.first(where: { $0.0 == expr[pos] && $0.1 == next }) {
                token(t.2)
                pos += 2
                continue
            }
            if let t = Self.oneCharTokens[expr[pos]] {
                token(t)
                pos += 1
                continue
            }
            complain(line, "Invalid character \(expr[pos]) in #if-expression")
            failed = true
            pos += 1
        }
        token(.eof)
        if tokens.count == 2, tokens[0].isValue, tokens[1] == .eof {
            return tokens[0].value != 0
        }
        return false
    }

    private func wordValue(_ w: [UInt8]) -> Int32 {
        guard let f = w.first, f >= 0x30 && f <= 0x39 else { return 0 }
        var s = string(w)
        while let l = s.last, l == "U" || l == "L" { s.removeLast() }
        let lower = s.lowercased()
        let parsed: UInt64?
        if lower.hasPrefix("0x") {
            parsed = UInt64(lower.dropFirst(2), radix: 16)
        } else if lower.hasPrefix("0") && lower.count > 1 {
            parsed = UInt64(lower.dropFirst(), radix: 8)
        } else {
            parsed = UInt64(lower, radix: 10)
        }
        guard let v = parsed else {
            complain(line, "Trailing garbage after integer constant")
            failed = true
            return 0
        }
        if v > UInt64(Int32.max) {
            complain(line, "Integer constant too large")
            failed = true
            return Int32.max
        }
        return Int32(v)
    }

    private func token(_ t: Token) {
        tokens.append(t)
        reduce()
    }

    func reduce() {
        while true {
            let n = tokens.count
            let t1: Token? = n >= 1 ? tokens[n - 1] : nil
            let t2: Token? = n >= 2 ? tokens[n - 2] : nil
            let t3: Token? = n >= 3 ? tokens[n - 3] : nil
            if n >= 3, t3 == .lparen, t2!.isValue, t1 == .rparen {
                tokens.remove(at: n - 1)
                tokens.remove(at: n - 3)
                continue
            }
            if n >= 2, n == 2 || t3!.isOperator || t3 == .lparen,
               t2!.isUnary, t1!.isValue {
                tokens[n - 1] = .value(unary(t2!, t1!.value))
                tokens.remove(at: n - 2)
                continue
            }
            if n >= 2, n == 2 || t3!.isOperator || t3 == .lparen,
               t2 != .lparen, !t2!.isValue, t1!.isValue {
                complain(line, "Invalid unary operator")
                failed = true
                tokens.remove(at: n - 2)
                continue
            }
            let t4: Token? = n >= 4 ? tokens[n - 4] : nil
            if n >= 4, t4!.isValue, t3!.isBinary, t2!.isValue {
                if t1!.precedence >= t3!.precedence {
                    tokens[n - 4] = .value(binary(t4!.value, t3!, t2!.value))
                    tokens.remove(at: n - 2)
                    tokens.remove(at: n - 3)
                    continue
                }
                break
            }
            let t5: Token? = n >= 5 ? tokens[n - 5] : nil
            let t6: Token? = n >= 6 ? tokens[n - 6] : nil
            if n >= 6, t6!.isValue, t5 == .ques, t4!.isValue, t3 == .colon,
               t2!.isValue, !t1!.isOperator {
                tokens[n - 6] = .value(t6!.value != 0 ? t4!.value : t2!.value)
                tokens.removeSubrange((n - 5)...(n - 2))
                continue
            }
            if n >= 2, t2 == .lparen, t1 == .rparen {
                complain(line, "Value expected within ()")
                failed = true
                tokens.remove(at: n - 1)
                continue
            }
            if n >= 2, t2!.isValue, t1!.isValue {
                complain(line, "Operator expected")
                failed = true
                tokens.remove(at: n - 1)
                continue
            }
            if n >= 2, t2!.isOperator, t1 == .eof {
                complain(line, "Value expected after operator")
                failed = true
                tokens.remove(at: n - 2)
                continue
            }
            if n == 2, t2!.isValue, t1 == .rparen {
                complain(line, "Excess right parenthesis")
                failed = true
                tokens.remove(at: n - 1)
                continue
            }
            if n == 3, t3 == .lparen, t2!.isValue, t1 == .eof {
                complain(line, "Unclosed left parenthesis")
                failed = true
                tokens.remove(at: n - 3)
                continue
            }
            if n == 2, t2!.isValue, t1 == .eof { break }
            if n >= 1, t1 == .eof {
                complain(line, "Parse error")
                failed = true
                break
            }
            break
        }
    }

    private func unary(_ op: Token, _ v: Int32) -> Int32 {
        switch op {
        case .bang: return v == 0 ? 1 : 0
        case .tilde: return ~v
        case .minus: return 0 &- v
        default: return v
        }
    }

    private func binary(_ l: Int32, _ op: Token, _ r: Int32) -> Int32 {
        func b(_ x: Bool) -> Int32 { x ? 1 : 0 }
        switch op {
        case .pipePipe: return b(l != 0 || r != 0)
        case .ampAmp: return b(l != 0 && r != 0)
        case .pipe: return l | r
        case .caret: return l ^ r
        case .amp: return l & r
        case .eqEq: return b(l == r)
        case .bangEq: return b(l != r)
        case .lt: return b(l < r)
        case .gt: return b(l > r)
        case .ltEq: return b(l <= r)
        case .gtEq: return b(l >= r)
        case .ltLt, .gtGt:
            var r = r
            if r < 0 || r >= 32 {
                complain(line, r < 0 ? "Negative bit-shift" : "Bit-shift farther than type width")
                failed = true
                r = 0
            }
            if op == .ltLt { return Int32(bitPattern: UInt32(bitPattern: l) << UInt32(r)) }
            return l >> r
        case .plus, .minus:
            let (v, overflow) = op == .plus ? l.addingReportingOverflow(r) : l.subtractingReportingOverflow(r)
            if overflow {
                let positive = op == .plus ? r > 0 : r < 0
                complain(line, positive ? "Integer overflow" : "Integer underflow")
                failed = true
                return positive ? Int32.max : Int32.min
            }
            return v
        case .star:
            let (v, overflow) = l.multipliedReportingOverflow(by: r)
            if overflow {
                let positive = (l < 0) == (r < 0)
                complain(line, positive ? "Integer overflow" : "Integer underflow")
                failed = true
                return positive ? Int32.max : Int32.min
            }
            return v
        case .slash, .pct:
            if r == 0 {
                complain(line, op == .slash ? "Division by zero" : "Modulus by zero")
                failed = true
                return 0
            }
            if l == Int32.min && r == -1 { return op == .slash ? Int32.min : 0 }
            return op == .slash ? l / r : l % r
        default:
            return 0
        }
    }
}
