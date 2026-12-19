// From an EXEC_STRING to the words of a command (DtSvc CmdUtility.c,
// `_DtCmdStringToArrayOfStrings`). There is no shell in between unless the
// action names one.
//
// C put the arguments in the string first and split it after that, so a
// blank or a quote in a file name changed the command. Here the string is
// split as it was written and an argument goes whole into its word. Where
// that word is the code of a shell (`sh -c '…'`), the argument is also quoted
// for that shell.

public enum ShellQuoting {
    /// `text` as one word of a shell command.
    public static func quote(_ text: String) -> String {
        let safe = !text.isEmpty && text.utf8.allSatisfy { c in
            switch c {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"): true
            default: "/._-+,:@%=".utf8.contains(c)
            }
        }
        return safe ? text : "'" + escape(text, in: "'") + "'"
    }

    /// `text` inside quotes that are already open.
    static func escape(_ text: String, in quote: Character) -> String {
        if quote == "'" { return text.split(separator: "'", omittingEmptySubsequences: false).joined(separator: "'\\''") }
        var result = ""
        for c in text {
            if "\\\"$`".contains(c) { result.append("\\") }
            result.append(c)
        }
        return result
    }

    public static func join(_ words: [String]) -> String { words.map(quote).joined(separator: " ") }
}

struct WordBuilder {
    private(set) var words: [String] = []
    private var current: String?
    /// The quote of the command that is open.
    private var quote: Character?
    private var escaped = false
    /// The quotes of the shell whose code the current word is.
    private var code = false
    private var codeQuote: Character?
    private var codeEscaped = false

    static func split(_ text: String) -> [String] {
        var builder = WordBuilder()
        builder.text(text)
        return builder.finish()
    }

    mutating func finish() -> [String] {
        if escaped { append("\\") }
        end()
        return words
    }

    /// Text of the action itself.
    mutating func text(_ text: String) {
        for c in text {
            if escaped {
                escaped = false
                // In "…" a backslash is only special before these.
                if quote == "\"", !"\"\\$`".contains(c) { append("\\") }
                append(c)
            } else if c == "\\", quote != "'" {
                escaped = true
            } else if c == quote {
                quote = nil
            } else if quote != nil {
                append(c)
            } else if c == "'" || c == "\"" {
                begin()
                quote = c
            } else if c.isBlank || c.isNewline {
                end()
            } else {
                append(c)
            }
        }
    }

    /// Arguments: each is one word, or a part of one.
    mutating func insert(_ values: [String]) {
        for (index, value) in values.enumerated() {
            if index > 0 {
                if quote == nil && !code { end() } else { append(" ") }
            }
            begin()
            guard code else { current? += value; continue }
            current? += codeQuote.map { ShellQuoting.escape(value, in: $0) } ?? ShellQuoting.quote(value)
        }
    }

    private mutating func begin() {
        guard current == nil else { return }
        current = ""
        code = startsShellCode
        codeQuote = nil
        codeEscaped = false
    }

    private mutating func append(_ c: Character) {
        begin()
        current?.append(c)
        guard code else { return }
        if codeEscaped {
            codeEscaped = false
        } else if c == "\\", codeQuote != "'" {
            codeEscaped = true
        } else if c == codeQuote {
            codeQuote = nil
        } else if codeQuote == nil, c == "'" || c == "\"" {
            codeQuote = c
        }
    }

    private mutating func end() {
        if let current { words.append(current) }
        current = nil
    }

    /// After `sh -c`, `ksh -xc`, `su user -c`.
    private var startsShellCode: Bool {
        guard let option = words.last, option.hasPrefix("-"), !option.hasPrefix("--"), option.hasSuffix("c") else { return false }
        return words.dropLast().contains { word in
            let name = word.split(separator: "/").last ?? ""
            return name.hasSuffix("sh") || name == "su"
        }
    }
}
