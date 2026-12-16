import Foundation

public enum PAMConfigurationParser {
    /// Parses the classic CDE/Solaris `service type control module args...` format.
    public static func parse(_ text: String) throws -> [PAMConfigEntry] {
        var result: [PAMConfigEntry] = []
        for (offset, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            let lineNumber = offset + 1
            let tokens = try tokenize(rawLine, line: lineNumber)
            guard !tokens.isEmpty else { continue }
            guard tokens.count >= 4 else {
                throw PAMConfigurationError(line: lineNumber, reason: "expected service, type, control, and module path")
            }
            guard let type = PAMModuleType(rawValue: tokens[1].lowercased()) else {
                throw PAMConfigurationError(line: lineNumber, reason: "unknown module type '\(tokens[1])'")
            }
            guard let control = PAMControl(rawValue: tokens[2].lowercased()) else {
                throw PAMConfigurationError(line: lineNumber, reason: "unknown control '\(tokens[2])'")
            }
            result.append(PAMConfigEntry(service: tokens[0], type: type, control: control,
                                         modulePath: tokens[3], arguments: Array(tokens.dropFirst(4)),
                                         line: lineNumber))
        }
        return result
    }

    /// Uses service-specific entries when present for the requested type, with `other` fallback.
    public static func entries(for service: String, type: PAMModuleType,
                               in entries: [PAMConfigEntry]) -> [PAMConfigEntry] {
        let specific = entries.filter { $0.service == service && $0.type == type }
        if !specific.isEmpty { return specific }
        return entries.filter { $0.service == "other" && $0.type == type }
    }

    private static func tokenize(_ line: String, line lineNumber: Int) throws -> [String] {
        var tokens: [String] = [], current = ""
        var quote: Character?, escaped = false, tokenStarted = false
        for character in line {
            if escaped { current.append(character); escaped = false; tokenStarted = true; continue }
            if character == "\\" { escaped = true; tokenStarted = true; continue }
            if let activeQuote = quote {
                if character == activeQuote { quote = nil } else { current.append(character) }
                tokenStarted = true
                continue
            }
            if character == "'" || character == "\"" { quote = character; tokenStarted = true; continue }
            if character == "#" { break }
            if character.isWhitespace {
                if tokenStarted { tokens.append(current); current = ""; tokenStarted = false }
            } else { current.append(character); tokenStarted = true }
        }
        if escaped { current.append("\\") }
        if quote != nil { throw PAMConfigurationError(line: lineNumber, reason: "unterminated quoted argument") }
        if tokenStarted { tokens.append(current) }
        return tokens
    }
}
