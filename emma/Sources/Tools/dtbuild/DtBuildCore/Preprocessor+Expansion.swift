import Foundation

extension Preprocessor {
    // MARK: Expansion (macro.c)

    final class Expansion {
        enum State { case normal, wantLParen, noArg, haveArg }
        var state = State.normal
        /// nil while collecting the argument of `defined`.
        var macro: Macro?
        var args: [[UInt8]] = []
        var parens = 0
        let toBuffer: Bool
        let honorDefined: Bool
        var buffer: [UInt8] = []
        init(toBuffer: Bool, honorDefined: Bool) {
            self.toBuffer = toBuffer
            self.honorDefined = honorDefined
        }
    }

    func expand(_ s: [UInt8], honorDefined: Bool) -> [UInt8] {
        let es = Expansion(toBuffer: true, honorDefined: honorDefined)
        scan(es, s[...])
        gotEOF(es)
        return es.buffer
    }

    func sendLine(_ s: [UInt8]) {
        scan(main, s[...])
        if main.state == .normal {
            if !s.isEmpty { emit([0x0A]) }
        } else {
            gotWS(main, [0x20])
        }
    }

    private func send(_ es: Expansion, _ s: ArraySlice<UInt8>) {
        if es.toBuffer { es.buffer += s } else { emit(s) }
    }

    private func scan(_ es: Expansion, _ input: ArraySlice<UInt8>) {
        var b = input
        var inQuote = false
        var quote: UInt8 = 0
        while let c = b.first {
            let ws = b.prefix(while: isWS)
            if !ws.isEmpty {
                gotWS(es, ws)
                b = b.dropFirst(ws.count)
                continue
            }
            let word = b.prefix(while: isAlnum)
            if !inQuote && !word.isEmpty {
                gotWord(es, word)
                b = b.dropFirst(word.count)
                continue
            }
            let next: UInt8? = b.count > 1 ? b[b.startIndex + 1] : nil
            if !inQuote && c == 0x2F && next == 0x2A {
                // Up to, not including, the closing "*/".
                var n = b.count
                var i = b.startIndex
                while i + 1 < b.endIndex {
                    if b[i] == 0x2A && b[i + 1] == 0x2F { n = i - b.startIndex; break }
                    i += 1
                }
                gotWS(es, b.prefix(n))
                b = b.dropFirst(n)
                continue
            }
            if !inQuote && c == 0x28 { gotLParen(es, b.prefix(1)); b = b.dropFirst(); continue }
            if !inQuote && c == 0x29 { gotRParen(es, b.prefix(1)); b = b.dropFirst(); continue }
            if !inQuote && c == 0x2C { gotComma(es, b.prefix(1)); b = b.dropFirst(); continue }
            if c == 0x5C && (next == 0x22 || next == 0x27) {
                gotOther(es, b.prefix(2))
                b = b.dropFirst(2)
                continue
            }
            if !inQuote && (c == 0x22 || c == 0x27) {
                inQuote = true
                quote = c
            } else if inQuote && c == quote {
                inQuote = false
            }
            gotOther(es, b.prefix(1))
            b = b.dropFirst()
        }
    }

    private func newArg(_ es: Expansion, _ s: ArraySlice<UInt8>) { es.args.append(Array(s)) }
    private func appendArg(_ es: Expansion, _ s: ArraySlice<UInt8>) { es.args[es.args.count - 1] += s }

    private func gotWS(_ es: Expansion, _ s: ArraySlice<UInt8>) {
        switch es.state {
        case .normal: send(es, s)
        case .wantLParen: break
        case .noArg: newArg(es, s); es.state = .haveArg
        case .haveArg: appendArg(es, s)
        }
    }

    private func gotWord(_ es: Expansion, _ s: ArraySlice<UInt8>) {
        switch es.state {
        case .normal:
            if es.honorDefined && s.elementsEqual("defined".utf8) {
                es.macro = nil
                es.state = .wantLParen
                return
            }
            guard let m = macros[Array(s)], !m.inUse else {
                send(es, s)
                return
            }
            es.macro = m
            if m.hasParams {
                es.state = .wantLParen
            } else {
                runMacro(es)
            }
        case .wantLParen:
            if es.macro != nil {
                missingArgs(es, needSpace: true)
                es.state = .normal
                gotWord(es, s)
            } else {
                newArg(es, s)
                es.state = .normal
                runMacro(es)
            }
        case .noArg: newArg(es, s); es.state = .haveArg
        case .haveArg: appendArg(es, s)
        }
    }

    private func gotLParen(_ es: Expansion, _ s: ArraySlice<UInt8>) {
        switch es.state {
        case .normal: send(es, s)
        case .wantLParen: es.state = .noArg
        case .noArg: newArg(es, s); es.state = .haveArg; es.parens += 1
        case .haveArg: appendArg(es, s); es.parens += 1
        }
    }

    private func gotRParen(_ es: Expansion, _ s: ArraySlice<UInt8>) {
        switch es.state {
        case .normal: send(es, s)
        case .wantLParen:
            missingArgs(es, needSpace: false)
            es.state = .normal
            gotRParen(es, s)
        case .noArg:
            if !es.args.isEmpty { newArg(es, s.prefix(0)) }
            es.state = .normal
            runMacro(es)
        case .haveArg:
            if es.parens > 0 {
                es.parens -= 1
                appendArg(es, s)
            } else {
                es.state = .normal
                runMacro(es)
            }
        }
    }

    private func gotComma(_ es: Expansion, _ s: ArraySlice<UInt8>) {
        switch es.state {
        case .normal: send(es, s)
        case .wantLParen:
            missingArgs(es, needSpace: false)
            es.state = .normal
            gotComma(es, s)
        case .noArg: newArg(es, s.prefix(0))
        case .haveArg:
            if es.parens > 0 { appendArg(es, s) } else { es.state = .noArg }
        }
    }

    private func gotOther(_ es: Expansion, _ s: ArraySlice<UInt8>) {
        switch es.state {
        case .normal: send(es, s)
        case .wantLParen:
            missingArgs(es, needSpace: false)
            es.state = .normal
            gotOther(es, s)
        case .noArg: newArg(es, s); es.state = .haveArg
        case .haveArg: appendArg(es, s)
        }
    }

    func gotEOF(_ es: Expansion) {
        switch es.state {
        case .normal: break
        case .wantLParen: missingArgs(es, needSpace: false)
        case .noArg, .haveArg:
            if let m = es.macro {
                complain(line, "Unclosed argument list for macro \(string(m.name))")
            } else {
                complain(line, "Unclosed argument list for defined()")
            }
            failed = true
            es.args = []
        }
        es.state = .normal
        es.macro = nil
        es.parens = 0
    }

    /// A function-like macro written without arguments stays as its name.
    private func missingArgs(_ es: Expansion, needSpace: Bool) {
        guard let m = es.macro else {
            send(es, Array("defined".utf8)[...])
            return
        }
        send(es, m.name[...])
        if needSpace { send(es, [0x20][...]) }
    }

    private func runMacro(_ es: Expansion) {
        guard let m = es.macro else {
            if es.args.count != 1 {
                complain(line, "Too many arguments for defined()")
                failed = true
                send(es, [0x30][...])
                return
            }
            send(es, [macros[es.args[0]] != nil ? 0x31 : 0x30][...])
            es.args = []
            return
        }
        m.inUse = true
        let substituted = substitute(m, es)
        es.args = []
        let expanded = expand(substituted, honorDefined: false)
        scan(es, expanded[...])
        m.inUse = false
    }

    private func substitute(_ m: Macro, _ es: Expansion) -> [UInt8] {
        if es.args.isEmpty && m.params.count == 1 {
            es.args.append([])
        }
        if es.args.count != m.params.count {
            complain(line, "Wrong number of arguments for macro \(string(m.name)); "
                + "found \(es.args.count), expected \(m.params.count)")
            failed = true
            while es.args.count < m.params.count { es.args.append([]) }
        }
        var out: [UInt8] = []
        for item in m.expansion {
            switch item {
            case .text(let t): out += t
            case .param(let n): out += es.args[n]
            case .file: out += Array("\"\(fileName)\"".utf8)
            case .line: out += Array(String(line).utf8)
            }
        }
        return out
    }
}
