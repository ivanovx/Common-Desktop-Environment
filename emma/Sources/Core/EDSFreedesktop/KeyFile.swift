// The key files of freedesktop.org: `[Group]` lines and `Key=Value` lines.

public struct KeyFile: Equatable, Sendable {
    public private(set) var groups: [String: [String: String]] = [:]

    /// Keeps only `wanted` groups when given: an index of all applications
    /// is long and one section of it is asked for.
    public init(_ text: String, groups wanted: Set<String>? = nil) {
        var group: String?
        // By bytes: a \r\n is one Character, and this is much faster.
        for raw in text.utf8.split(whereSeparator: { $0 == 0x0A || $0 == 0x0D }) {
            let line = Self.trimmed(raw)
            guard let first = line.first, first != UInt8(ascii: "#") else { continue }
            if first == UInt8(ascii: "["), line.last == UInt8(ascii: "]") {
                let name = String(Substring(line.dropFirst().dropLast()))
                group = wanted?.contains(name) ?? true ? name : nil
            } else if let group, let mark = line.firstIndex(of: UInt8(ascii: "=")) {
                let key = String(Substring(Self.trimmed(line[..<mark])))
                // The first one wins, as in GLib's readers of such lists.
                if groups[group]?[key] == nil {
                    groups[group, default: [:]][key] = String(Substring(Self.trimmed(line[line.index(after: mark)...])))
                }
            }
        }
    }

    public func value(_ key: String, in group: String) -> String? { groups[group]?[key] }

    public func list(_ key: String, in group: String) -> [String] {
        Self.list(value(key, in: group) ?? "")
    }

    public static func list(_ text: String) -> [String] {
        text.split(separator: ";").map(String.init)
    }

    /// The value with its escapes (\s \n \t \r \\) read; nil when one is wrong.
    public static func unescape(_ value: String) -> String? {
        guard value.utf8.contains(UInt8(ascii: "\\")) else { return value }
        var output = "", escaped = false
        for character in value {
            guard escaped else {
                if character == "\\" { escaped = true } else { output.append(character) }
                continue
            }
            switch character {
            case "s": output.append(" ")
            case "n": output.append("\n")
            case "t": output.append("\t")
            case "r": output.append("\r")
            case "\\": output.append("\\")
            default: return nil
            }
            escaped = false
        }
        return escaped ? nil : output
    }

    private static func trimmed(_ text: Substring.UTF8View) -> Substring.UTF8View {
        func isBlank(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 }
        var text = text.drop(while: isBlank)
        while let last = text.last, isBlank(last) { text = text.dropLast() }
        return text
    }
}
