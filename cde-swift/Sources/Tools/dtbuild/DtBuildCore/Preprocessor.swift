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
    public internal(set) var failed = false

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

    var macros: [[UInt8]: Macro] = [:]

    var tokens: [Token] = []

    var conditions: [Condition] = []
    /// Set by #line: the number of the next line read.
    var lineOverride: Int?

    var main = Expansion(toBuffer: false, honorDefined: false)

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
        names.append("__ELF__")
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

    func install(_ m: Macro, line: Int) {
        if let old = macros[m.name] {
            if !old.same(as: m) {
                complain(line, "Warning: non-identical redefinition of \(string(m.name))")
            }
            return
        }
        macros[m.name] = m
    }

    func checkIdentifier(_ s: [UInt8], what: String, line: Int) {
        if !isIdentifier(s) {
            complain(line, "Invalid \(what) \(string(s))")
            failed = true
        }
    }

    // MARK: Running

    var fileName = "<standard-input>"
    var dir = "."
    var line = 1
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

    func complain(_ line: Int, _ text: String) {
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

    func readLines(_ input: [UInt8]) {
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

    // MARK: Output (output.c)

    private var lineBuffer: [UInt8] = []
    var inComment = false

    func emit(_ s: ArraySlice<UInt8>) {
        lineBuffer += s
        if s.count == 1 && s.first == 0x0A {
            filter(lineBuffer)
            lineBuffer = []
        }
    }

    func emit(_ s: [UInt8]) { emit(s[...]) }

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

    // MARK: Characters

    /// As tradcpp has it: the empty string counts.
    func isIdentifier(_ s: [UInt8]) -> Bool {
        s.allSatisfy(isAlnum) && !(s.first.map { $0 >= 0x30 && $0 <= 0x39 } ?? false)
    }
    func isWS(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0C || c == 0x0B }
    func isAlnum(_ c: UInt8) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F
    }
    func string(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self) }
}
