/// One option of the printer's PPD, from `lpoptions -p printer -l`:
/// "PageSize/Media Size: Letter *A4 Legal".
public struct PrinterOption: Equatable, Sendable {
    public var key: String
    public var label: String
    public var choices: [String]
    public var current: String?

    public static func parse(_ text: String) -> [PrinterOption] {
        text.split(separator: "\n").compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = line[..<colon]
            let parts = name.split(separator: "/", maxSplits: 1)
            guard let key = parts.first.map(String.init), !key.isEmpty else { return nil }
            var current: String?
            let choices = line[line.index(after: colon)...].split(separator: " ").map { word -> String in
                if word.hasPrefix("*") {
                    current = String(word.dropFirst())
                    return String(word.dropFirst())
                }
                return String(word)
            }
            return PrinterOption(key: key, label: parts.count > 1 ? String(parts[1]) : key, choices: choices, current: current)
        }
    }

    /// The page sizes of C's dtpdm, for a printer that names none.
    public static let standardSizes = ["A3", "A4", "A5", "B4", "B5", "Letter", "Legal", "Executive", "Ledger", "Env10", "EnvC5", "EnvDL"]
}
