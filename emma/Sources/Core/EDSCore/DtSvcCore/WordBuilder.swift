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
