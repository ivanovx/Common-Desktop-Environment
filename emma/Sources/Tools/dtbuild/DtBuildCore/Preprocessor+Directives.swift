import Foundation

extension Preprocessor {
    // MARK: Directives (directive.c)

    struct Condition {
        var current: Bool
        var everTrue: Bool
        var seenElse = false
        init(current: Bool) {
            self.current = current
            everTrue = current
        }
    }

    private var active: Bool { conditions[conditions.count - 1].current }

    func gotLine(_ text: [UInt8]) {
        if text.first == 0x23 {
            var skip = 1
            while skip < text.count && isWS(text[skip]) { skip += 1 }
            directive(Array(text[skip...]))
        } else if active {
            sendLine(text)
        }
    }

    typealias Handler = (Preprocessor) -> ([UInt8]) -> Void
    static let directives: [(String, Bool, Handler)] = [
        ("define", true, { $0.doDefine }),
        ("elif", false, { $0.doElif }),
        ("else", false, { $0.doElse }),
        ("endif", false, { $0.doEndif }),
        ("error", true, { $0.doError }),
        ("if", false, { $0.doIf }),
        ("ifdef", false, { $0.doIfdef }),
        ("ifndef", false, { $0.doIfndef }),
        ("include", true, { $0.doInclude }),
        ("line", true, { $0.doLine }),
        ("pragma", true, { $0.doPragma }),
        ("undef", true, { $0.doUndef }),
        ("warning", true, { $0.doWarning }),
    ]

    func directive(_ text: [UInt8]) {
        for (name, ifSkip, handler) in Self.directives {
            let n = Array(name.utf8)
            guard text.count >= n.count, Array(text[0..<n.count]) == n,
                  text.count == n.count || isWS(text[n.count]) else { continue }
            if ifSkip && !active { return }
            var rest = Array(text[n.count...])
            while let f = rest.first, isWS(f) { rest.removeFirst() }
            while let l = rest.last, isWS(l) { rest.removeLast() }
            handler(self)(rest)
            return
        }
        let bare = uncomment(text)
        if bare.isEmpty { return }
        let word = bare.prefix { !isWS($0) }
        complain(line, "Unknown directive #\(string(Array(word)))")
        failed = true
    }

    /// Drops comments and trailing whitespace from a directive argument.
    func uncomment(_ s: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var lastNonWS = -1
        var inComment = false, inEsc = false, inQuote = false
        var quote: UInt8 = 0
        var i = 0
        while i < s.count {
            let c = s[i]
            let next: UInt8 = i + 1 < s.count ? s[i + 1] : 0
            if inComment {
                if c == 0x2A && next == 0x2F {
                    i += 1
                    inComment = false
                }
            } else if !inQuote && c == 0x2F && next == 0x2A {
                inComment = true
            } else {
                if inEsc {
                    inEsc = false
                } else if c == 0x5C {
                    inEsc = true
                } else if !inQuote && (c == 0x22 || c == 0x27) {
                    inQuote = true
                    quote = c
                } else if inQuote && c == quote {
                    inQuote = false
                }
                out.append(c)
                if !isWS(c) { lastNonWS = out.count - 1 }
            }
            i += 1
        }
        if lastNonWS >= 0 { out.removeSubrange((lastNonWS + 1)...) }
        return out
    }

    private func oneWord(_ what: String, _ s: [UInt8]) -> [UInt8] {
        if let i = s.firstIndex(where: isWS) {
            complain(line, "Garbage after \(what) argument")
            failed = true
            return Array(s[..<i])
        }
        return s
    }

    private func push(_ value: Bool) {
        var c = Condition(current: value)
        if !active {
            c.current = false
            c.everTrue = true
        }
        conditions.append(c)
    }

    private func doIf(_ s: [UInt8]) {
        let expr = uncomment(expand(s, honorDefined: true))
        push(active ? evaluate(expr) : false)
    }

    private func doIfdef(_ s: [UInt8]) {
        push(macros[oneWord("#ifdef", uncomment(s))] != nil)
    }

    private func doIfndef(_ s: [UInt8]) {
        push(macros[oneWord("#ifndef", uncomment(s))] == nil)
    }

    private func doElif(_ s: [UInt8]) {
        let top = conditions.count - 1
        if conditions[top].seenElse {
            complain(line, "#elif after #else")
            failed = true
        }
        if conditions[top].everTrue {
            conditions[top].current = false
        } else {
            let value = evaluate(uncomment(expand(s, honorDefined: true)))
            conditions[top].current = value
            conditions[top].everTrue = value
        }
    }

    private func doElse(_ s: [UInt8]) {
        let top = conditions.count - 1
        if conditions[top].seenElse {
            complain(line, "Multiple #else directives in one conditional")
            failed = true
        }
        conditions[top].current = !conditions[top].everTrue
        conditions[top].everTrue = true
        conditions[top].seenElse = true
    }

    private func doEndif(_ s: [UInt8]) {
        if conditions.count == 1 {
            complain(line, "Unmatched #endif")
            failed = true
        } else {
            conditions.removeLast()
        }
    }

    private func doDefine(_ s: [UInt8]) {
        var pos = s.firstIndex { isWS($0) || $0 == 0x28 } ?? s.count
        let name = Array(s[..<pos])
        var params: [UInt8]? = nil
        if pos < s.count && s[pos] == 0x28 {
            let argStart = pos + 1
            pos = s[argStart...].firstIndex { $0 == 0x28 || $0 == 0x29 } ?? s.count
            if pos == s.count {
                complain(line, "Unclosed macro parameter list")
                failed = true
                return
            }
            if s[pos] == 0x28 {
                complain(line, "Left parenthesis in macro parameters")
                failed = true
                return
            }
            params = Array(s[argStart..<pos])
            pos += 1
        } else if pos < s.count {
            pos += 1
        }
        while pos < s.count && isWS(s[pos]) { pos += 1 }
        let body = Array(s[pos...])

        let m = Macro(name: name)
        checkIdentifier(name, what: "macro name", line: line)
        if let params {
            m.hasParams = true
            for raw in params.split(separator: 0x2C, omittingEmptySubsequences: false) {
                var p = Array(raw)
                while let f = p.first, isWS(f) { p.removeFirst() }
                while let l = p.last, isWS(l) { p.removeLast() }
                if !isIdentifier(p) {
                    complain(line, "Invalid macro parameter name \(string(p))")
                    failed = true
                } else {
                    m.params.append(p)
                }
            }
            m.expansion = parseExpansion(body, params: m.params)
        } else {
            m.expansion = [.text(body)]
        }
        install(m, line: line)
    }

    /// Splits a body into text and parameter references; parameters are
    /// found by name anywhere, quotes included.
    private func parseExpansion(_ b: [UInt8], params: [[UInt8]]) -> [Item] {
        var items: [Item] = []
        var blockStart = 0, pos = 0
        while pos < b.count {
            while pos < b.count && isWS(b[pos]) { pos += 1 }
            if pos < b.count && isAlnum(b[pos]) {
                let wordStart = pos
                while pos < b.count && isAlnum(b[pos]) { pos += 1 }
                if let n = params.firstIndex(of: Array(b[wordStart..<pos])) {
                    if wordStart > blockStart {
                        items.append(.text(Array(b[blockStart..<wordStart])))
                    }
                    items.append(.param(n))
                    blockStart = pos
                }
                continue
            }
            if pos < b.count { pos += 1 }
        }
        if pos > blockStart {
            items.append(.text(Array(b[blockStart..<pos])))
        }
        return items
    }

    private func doUndef(_ s: [UInt8]) {
        macros[oneWord("#undef", uncomment(s))] = nil
    }

    private func doInclude(_ s: [UInt8]) {
        let plain = uncomment(s)
        if include(plain) { return }
        let text = uncomment(expand(plain, honorDefined: false))
        if include(text) { return }
        complain(line, "Illegal #include directive")
        failed = true
    }

    private func include(_ s: [UInt8]) -> Bool {
        guard s.count > 2 else { return false }
        let quoted = s.first == 0x22 && s.last == 0x22
        let bracketed = s.first == 0x3C && s.last == 0x3E
        guard quoted || bracketed else { return false }
        let name = string(Array(s[1..<(s.count - 1)]))
        var dirs = includePath
        if quoted { dirs.insert(dir, at: 0) } else {
            dirs += ["/usr/local/include", "/usr/include"]
        }
        let found = name.hasPrefix("/") ? [name] : dirs.map { ($0 as NSString).appendingPathComponent(name) }
        guard let path = found.first(where: { FileManager.default.isReadableFile(atPath: $0) }),
              let data = FileManager.default.contents(atPath: path) else {
            complain(line, "Include file \(name) not found")
            failed = true
            return true
        }
        let saved = (fileName, dir, line)
        fileName = path
        dir = (path as NSString).deletingLastPathComponent
        line = 1
        readLines(Array(data))
        (fileName, dir, line) = saved
        return true
    }

    private func doLine(_ s: [UInt8]) {
        let text = uncomment(expand(s, honorDefined: true))
        let digits = text.prefix { $0 >= 0x30 && $0 <= 0x39 }
        guard let n = Int(string(Array(digits))) else {
            complain(line, "Invalid line number in #line directive")
            failed = true
            return
        }
        var rest = Array(text[digits.count...])
        while let f = rest.first, isWS(f) { rest.removeFirst() }
        if rest.count > 2 && rest.first == 0x22 && rest.last == 0x22 {
            fileName = string(Array(rest[1..<(rest.count - 1)]))
        } else if !rest.isEmpty {
            complain(line, "Invalid file name in #line directive")
            failed = true
            return
        }
        lineOverride = n
    }

    private func doWarning(_ s: [UInt8]) {
        complain(line, "#warning: \(string(expand(s, honorDefined: false)))")
    }

    private func doError(_ s: [UInt8]) {
        complain(line, "#error: \(string(expand(s, honorDefined: false)))")
        failed = true
    }

    private func doPragma(_ s: [UInt8]) {
        complain(line, "#pragma \(string(s))")
        failed = true
    }
}
