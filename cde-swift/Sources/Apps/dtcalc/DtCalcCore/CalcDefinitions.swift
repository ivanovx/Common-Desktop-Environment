import Foundation

/// The file .dtcalcrc: "C3 3.14 pi", "F1 2x comment", "R0 5". The one in
/// the home directory is read first, then that of the current directory.
public enum CalcDefinitions {
    public static let fileName = ".dtcalcrc"
    public enum Kind: Character, Sendable { case constant = "C", function = "F" }

    /// `convert`: "\c" is a control character, blanks do not count.
    public static func decode(_ text: String) -> String {
        var isControl = false
        return String(text.compactMap { character -> Character? in
            if character == " " { return nil }
            if character == "\\" { isControl = true; return nil }
            defer { isControl = false }
            return isControl && character.isASCII ? control(character) : character
        })
    }

    public static func encode(_ keys: String) -> String {
        String(keys.flatMap { key -> [Character] in
            guard let code = key.asciiValue, code < 32 else { return [key] }
            return ["\\", Character(UnicodeScalar(code + 96))]
        })
    }

    public static func read(_ text: String, into engine: inout CalcEngine) {
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count >= 2, parts[0].count == 2, line.first != " ", let index = parts[0].last?.wholeNumberValue, (0...9).contains(index) else { continue }
            let comment = parts.count > 2 ? parts[2].trimmingCharacters(in: .whitespaces) : "", value = String(parts[1])
            switch parts[0].first?.uppercased() {
            case "C" where CalcFormat.parse(value, base: .decimal) != nil: engine.constants[index] = .init(value, comment)
            case "F": engine.functions[index] = .init(decode(value), comment)
            case "R": if let number = CalcFormat.parse(value, base: .decimal) { engine.restore(memory: [index: number], financial: [:]) }
            default: break
            }
        }
    }

    /// The file with another definition. The old one becomes a comment.
    public static func changed(_ text: String, _ kind: Kind, _ index: Int, _ definition: CalcEngine.Definition) -> String {
        let mark = "\(kind.rawValue)\(index)"
        var lines = text.components(separatedBy: "\n").map { $0.uppercased().hasPrefix(mark) ? "#" + $0 : $0 }
        while lines.last == "" { lines.removeLast() }
        let value = kind == .function ? encode(definition.value) : definition.value
        if !value.isEmpty { lines.append("\(mark) \(value) \(definition.comment)".trimmingCharacters(in: .whitespaces)) }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The file that is there: first the current directory, then home.
    public static func path(home: String, directory: String) -> String {
        let local = directory + "/" + fileName
        return FileManager.default.fileExists(atPath: local) ? local : home + "/" + fileName
    }
}
