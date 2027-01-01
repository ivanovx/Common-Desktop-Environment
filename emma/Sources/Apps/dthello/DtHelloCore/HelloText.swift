import Foundation

/// The lines of the message: those of the string, then those of the files.
public enum HelloText {
    public static let maximumColumns = 160

    public static func lines(string: String, files: [String], maximum: Int) -> [String] {
        // The string may have "\n" as two characters, from a resource file.
        var lines = string.replacingOccurrences(of: "\\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        for file in files {
            var new = file.components(separatedBy: "\n")
            if new.last == "" { new.removeLast() }
            lines += new.map { String($0.drop { $0 == " " || $0 == "\t" }.prefix(maximumColumns)) }
        }
        return Array(lines.prefix(max(0, maximum)))
    }
}
