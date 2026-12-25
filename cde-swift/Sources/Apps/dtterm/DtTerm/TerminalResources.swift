import Foundation

/// Ordered X resource records. Names and values stay intact so widget-instance
/// selectors such as `Dtterm*dtTermView*scrollBar` remain distinguishable.
struct TerminalResources {
    private struct Entry {
        let components: [String]
        let value: String
        let order: Int
    }

    private var entries: [Entry] = []

    mutating func loadFile(_ path: String) {
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        load(contents)
    }

    mutating func load(_ text: String) {
        var logicalLines: [String] = []
        var pending = ""
        for physical in text.components(separatedBy: .newlines) {
            let line = physical.trimmingCharacters(in: .newlines)
            if pending.isEmpty && (line.trimmingCharacters(in: .whitespaces).isEmpty
                || line.trimmingCharacters(in: .whitespaces).hasPrefix("!")
                || line.trimmingCharacters(in: .whitespaces).hasPrefix("#")) { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let continues = trimmed.hasSuffix("\\")
            let part = continues ? String(trimmed.dropLast()) : line
            pending += part
            if !continues { logicalLines.append(pending); pending = "" }
        }
        if !pending.isEmpty { logicalLines.append(pending) }

        for line in logicalLines {
            guard let separator = firstUnescapedSeparator(in: line) else { continue }
            let key = String(line[..<separator]).trimmingCharacters(in: .whitespaces)
            let rawValue = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            let components = key.split(whereSeparator: { $0 == "." || $0 == "*" })
                .map { $0.lowercased() }
            guard !components.isEmpty else { continue }
            entries.append(Entry(components: components, value: unescape(rawValue), order: entries.count))
        }
    }

    func string(_ names: [String], default fallback: String) -> String {
        for name in names {
            let query = name.split(whereSeparator: { $0 == "." || $0 == "*" }).map { $0.lowercased() }
            guard !query.isEmpty else { continue }
            let candidates = entries.filter { entry in
                guard entry.components.count >= query.count else { return false }
                return Array(entry.components.suffix(query.count)) == query
            }
            if let best = candidates.max(by: { lhs, rhs in
                lhs.components.count == rhs.components.count ? lhs.order < rhs.order
                    : lhs.components.count < rhs.components.count
            }) { return best.value }
        }
        return fallback
    }

    func integer(_ names: [String], default fallback: Int) -> Int {
        for name in names {
            let value = string([name], default: "").trimmingCharacters(in: .whitespaces)
            if let number = Int(value) { return number }
            let digits = value.prefix { $0.isNumber || $0 == "-" }
            if let number = Int(String(digits)) { return number }
        }
        return fallback
    }

    func boolean(_ names: [String], default fallback: Bool) -> Bool {
        for name in names {
            let value = string([name], default: "").trimmingCharacters(in: .whitespaces).lowercased()
            if ["true", "yes", "on", "1"].contains(value) { return true }
            if ["false", "no", "off", "0"].contains(value) { return false }
        }
        return fallback
    }

    private func firstUnescapedSeparator(in line: String) -> String.Index? {
        var escaped = false
        for index in line.indices {
            let character = line[index]
            if escaped { escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if character == ":" || character == "=" { return index }
        }
        return nil
    }

    private func unescape(_ value: String) -> String {
        var result = "", escaped = false
        for character in value {
            if escaped {
                switch character {
                case "n": result.append("\n")
                case "t": result.append("\t")
                default: result.append(character)
                }
                escaped = false
            } else if character == "\\" { escaped = true }
            else { result.append(character) }
        }
        if escaped { result.append("\\") }
        return result
    }
}
