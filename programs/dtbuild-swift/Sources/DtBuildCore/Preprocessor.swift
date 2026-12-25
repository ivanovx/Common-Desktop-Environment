import Foundation

/// A traditional (K&R) C preprocessor that produces the same output as
/// NetBSD tradcpp 0.5.3, the tool the build used to turn the .src
/// templates (types, session files, dtopen, dtprintegrate) into data.
///
/// What it does, exactly as tradcpp does it:
///  - lines are joined at backslash-newline, CR before newline is dropped,
///    and a comment that spans lines is read as part of one line;
///  - a directive is a line whose first character is '#';
///  - blank lines are not written (as with tradcpp -P);
///  - comments are dropped unless `retainComments` (-C) is set;
///  - macro parameters are replaced even inside quotes, and a
///    function-like macro without arguments stays as its name.
public final class Preprocessor {
    public var retainComments = false
    public var includePath: [String] = []
    /// Diagnostics in tradcpp's "file:line: text" form.
    public private(set) var messages: [String] = []
    /// True after an error that makes tradcpp exit with failure.
    public private(set) var failed = false

    // MARK: Macros

    enum Item: Equatable {
        case text([UInt8])
        case param(Int)
        case file
        case line
    }

    final class Macro {
        let name: [UInt8]
        var hasParams = false
        var params: [[UInt8]] = []
        var expansion: [Item] = []
        var inUse = false
        init(name: [UInt8]) { self.name = name }

        func same(as other: Macro) -> Bool {
            name == other.name && hasParams == other.hasParams &&
                params == other.params && expansion == other.expansion
        }
    }

    private var macros: [[UInt8]: Macro] = [:]

    public init() {}

    /// The macros tradcpp defines for itself on this host.
    public func defineBuiltins() {
        add(magic: "__FILE__", .file)
        add(magic: "__LINE__", .line)
        for name in Self.hostMacros {
            define(name, "1")
        }
        define("__TRADCPP__", "0")
        define("__TRADCPP_MINOR__", "5")
        define("__VERSION__", "NetBSD tradcpp 0.5.3")
    }

    static var hostMacros: [String] {
        var names: [String] = []
        #if os(Linux)
        names.append("__linux__")
        #elseif os(FreeBSD)
        names += ["__FreeBSD__", "__unix__"]
        #elseif os(OpenBSD)
        names += ["__OpenBSD__", "__unix__"]
        #elseif os(macOS)
        names += ["__APPLE__", "__unix__"]
        #else
        names.append("__unix__")
        #endif
        #if arch(x86_64)
        names += ["__x86_64__", "__amd64__"]
        #elseif arch(i386)
        names += ["__i386__", "__i386"]
        #elseif arch(arm64)
        names.append("__aarch64__")
        #elseif arch(arm)
        names.append("__ARM__")
        #endif
        names.append(MemoryLayout<Int>.size == 8 ? "__LP64__" : "__ILP32__")
        #if !os(macOS)
        names.append("__ELF__")
        #endif
        return names
    }

    private func add(magic name: String, _ item: Item) {
        let m = Macro(name: Array(name.utf8))
        m.expansion = [item]
        install(m, line: 0)
    }

    /// -D name=value (value defaults to "1").
    public func define(_ name: String, _ value: String = "1") {
        let m = Macro(name: Array(name.utf8))
        checkIdentifier(m.name, what: "macro name", line: 0)
        m.expansion = [.text(Array(value.utf8))]
        install(m, line: 0)
    }

    /// -U name
    public func undefine(_ name: String) {
        macros[Array(name.utf8)] = nil
    }

    public func isDefined(_ name: String) -> Bool {
        macros[Array(name.utf8)] != nil
    }

    private func install(_ m: Macro, line: Int) {
        if let old = macros[m.name] {
            if !old.same(as: m) {
                complain(line, "Warning: non-identical redefinition of \(string(m.name))")
            }
            return
        }
        macros[m.name] = m
    }

    private func checkIdentifier(_ s: [UInt8], what: String, line: Int) {
        if !isIdentifier(s) {
            complain(line, "Invalid \(what) \(string(s))")
            failed = true
        }
    }

    // MARK: Running

    private var fileName = "<standard-input>"
    private var dir = "."
    private var line = 1
    private var output: [UInt8] = []

    /// Preprocesses one file's bytes and returns what tradcpp would write.
    public func process(_ input: [UInt8], name: String = "<standard-input>") -> [UInt8] {
        fileName = name
        dir = (name as NSString).deletingLastPathComponent
        if dir.isEmpty || name.hasPrefix("<") { dir = "." }
        output = []
        line = 1
        conditions = [Condition(current: true)]
        main = Expansion(toBuffer: false, honorDefined: false)
        readLines(input)
        while conditions.count > 1 {
            // A warning only, as in tradcpp.
            complain(line, "Missing #endif")
            conditions.removeLast()
        }
        gotEOF(main)
        flushPartial()
        return output
    }

    public func process(file path: String) -> [UInt8]? {
        guard let data = FileManager.default.contents(atPath: path) else {
            complain(0, "\(path): No such file or directory")
            failed = true
            return nil
        }
        return process(Array(data), name: path)
    }

    private func complain(_ line: Int, _ text: String) {
        messages.append(line > 0 ? "\(fileName):\(line): \(text)" : text)
    }

    // MARK: Lines (files.c)

    /// Where the line ends: comments carry across newlines, quotes and
    /// backslash escapes are honored.
    private func findEOL(_ b: [UInt8], _ start: Int, _ limit: Int) -> Int {
        var inComment = false, inQuote = false
        var quote: UInt8 = 0
        var i = start
        while i < limit {
            let c = b[i]
            if inComment {
                if i + 1 < limit && c == 0x2A && b[i + 1] == 0x2F {
                    i += 1
                    inComment = false
                }
            } else if !inQuote && i + 1 < limit && c == 0x2F && b[i + 1] == 0x2A {
                i += 1
                inComment = true
            } else if i + 1 < limit && c == 0x5C && b[i + 1] != 0x0A {
                i += 1
            } else if !inQuote && (c == 0x22 || c == 0x27) {
                inQuote = true
                quote = c
            } else if inQuote && c == quote {
                inQuote = false
            } else if c == 0x0A {
                return i
            }
            i += 1
        }
        return limit
    }

    private func readLines(_ input: [UInt8]) {
        var buf = input
        var lineStart = 0
        var nextLine = line
        while lineStart < buf.count {
            var lineEnd = findEOL(buf, lineStart, buf.count)
            if lineEnd >= buf.count {
                if buf.last == 0x0A {
                    complain(nextLine, "Unclosed comment")
                    failed = true
                } else {
                    complain(nextLine, "No newline at end of file")
                }
                buf.append(0x0A)
                lineEnd = buf.count - 1
            }
            let nextStart = lineEnd + 1
            nextLine += 1
            if lineEnd > lineStart && buf[lineEnd - 1] == 0x0D {
                lineEnd -= 1
            }
            if lineEnd > lineStart && buf[lineEnd - 1] == 0x5C {
                buf.removeSubrange((lineEnd - 1)..<nextStart)
                continue
            }
            let text = Array(buf[lineStart..<lineEnd])
            nextLine += text.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
            gotLine(text)
            if let n = lineOverride {
                nextLine = n
                lineOverride = nil
            }
            lineStart = nextStart
            line = nextLine
        }
    }

    // MARK: Directives (directive.c)

    private struct Condition {
        var current: Bool
        var everTrue: Bool
        var seenElse = false
        init(current: Bool) {
            self.current = current
            everTrue = current
        }
    }

    private var conditions: [Condition] = []
    private var active: Bool { conditions[conditions.count - 1].current }

    private func gotLine(_ text: [UInt8]) {
        if text.first == 0x23 {
            var skip = 1
            while skip < text.count && isWS(text[skip]) { skip += 1 }
            directive(Array(text[skip...]))
        } else if active {
            sendLine(text)
        }
    }

    private typealias Handler = (Preprocessor) -> ([UInt8]) -> Void
    private static let directives: [(String, Bool, Handler)] = [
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

    private func directive(_ text: [UInt8]) {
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

    /// Set by #line: the number of the next line read.
    private var lineOverride: Int?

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

    private var main = Expansion(toBuffer: false, honorDefined: false)

    func expand(_ s: [UInt8], honorDefined: Bool) -> [UInt8] {
        let es = Expansion(toBuffer: true, honorDefined: honorDefined)
        scan(es, s[...])
        gotEOF(es)
        return es.buffer
    }

    private func sendLine(_ s: [UInt8]) {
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

    private func gotEOF(_ es: Expansion) {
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

    // MARK: Output (output.c)

    private var lineBuffer: [UInt8] = []
    private var inComment = false

    private func emit(_ s: ArraySlice<UInt8>) {
        lineBuffer += s
        if s.count == 1 && s.first == 0x0A {
            filter(lineBuffer)
            lineBuffer = []
        }
    }

    private func emit(_ s: [UInt8]) { emit(s[...]) }

    private func flushPartial() {
        // tradcpp never writes a line that did not end.
        lineBuffer = []
    }

    /// Writes a finished line without its comments (or with, under -C).
    private func filter(_ b: [UInt8]) {
        var start = 0, pos = 0
        var inEsc = false, inQuote = false
        var quote: UInt8 = 0
        let len = b.count
        while pos < len - 1 {
            if !inQuote && b[pos] == 0x2F && b[pos + 1] == 0x2A {
                if !inComment {
                    if pos > start { output += b[start..<pos] }
                    start = pos
                    pos += 2
                    inComment = true
                    continue
                }
            } else if b[pos] == 0x2A && b[pos + 1] == 0x2F {
                if inComment {
                    pos += 2
                    if retainComments { output += b[start..<pos] }
                    start = pos
                    inComment = false
                    continue
                }
            }
            if inComment {
            } else if inEsc {
                inEsc = false
            } else if b[pos] == 0x5C {
                inEsc = true
            } else if !inQuote && (b[pos] == 0x22 || b[pos] == 0x27) {
                inQuote = true
                quote = b[pos]
            } else if inQuote && b[pos] == quote {
                inQuote = false
            }
            pos += 1
        }
        pos += 1
        if pos > start && (!inComment || retainComments) {
            output += b[start..<min(pos, len)]
        }
    }

    // MARK: #if expressions (eval.c)

    private enum Token: Equatable {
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

    private static let twoCharTokens: [(UInt8, UInt8, Token)] = [
        (0x7C, 0x7C, .pipePipe), (0x26, 0x26, .ampAmp), (0x3D, 0x3D, .eqEq),
        (0x21, 0x3D, .bangEq), (0x3C, 0x3D, .ltEq), (0x3E, 0x3D, .gtEq),
        (0x3C, 0x3C, .ltLt), (0x3E, 0x3E, .gtGt),
    ]
    private static let oneCharTokens: [UInt8: Token] = [
        0x3F: .ques, 0x3A: .colon, 0x7C: .pipe, 0x5E: .caret, 0x26: .amp,
        0x3C: .lt, 0x3E: .gt, 0x2B: .plus, 0x2D: .minus, 0x2A: .star,
        0x2F: .slash, 0x25: .pct, 0x21: .bang, 0x7E: .tilde, 0x28: .lparen, 0x29: .rparen,
    ]

    private var tokens: [Token] = []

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

    private func reduce() {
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

    // MARK: Characters

    /// As tradcpp has it: the empty string counts.
    private func isIdentifier(_ s: [UInt8]) -> Bool {
        s.allSatisfy(isAlnum) && !(s.first.map { $0 >= 0x30 && $0 <= 0x39 } ?? false)
    }
    private func isWS(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0C || c == 0x0B }
    private func isAlnum(_ c: UInt8) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F
    }
    private func string(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self) }
}
