import Foundation

/// X resource database with Xrm matching semantics: tight (`.`) and loose
/// (`*`) bindings, `?` wildcards, and name > class > wildcard precedence.
public struct ResourceDatabase: Sendable {
    struct Entry: Sendable {
        let components: [String]
        // tight[i] is true when component i is bound with `.` to the previous level.
        let tight: [Bool]
        let value: String
    }

    private var entries: [Entry] = []
    public private(set) var diagnostics: [String] = []

    public init() {}

    public init(_ text: String, source: String = "resource database") {
        merge(text, source: source)
    }

    public var isEmpty: Bool { entries.isEmpty }

    public mutating func merge(_ text: String, source: String = "resource database") {
        for line in Self.logicalLines(text) {
            guard let specification = line.specification, let value = line.value else {
                diagnostics.append("\(source):\(line.number): \(line.error ?? "malformed resource entry")")
                continue
            }
            guard let entry = Self.parseEntry(specification, value) else {
                diagnostics.append("\(source):\(line.number): invalid resource name '\(specification)'")
                continue
            }
            entries.append(entry)
        }
    }

    public mutating func merge(_ other: ResourceDatabase) {
        entries.append(contentsOf: other.entries)
        diagnostics.append(contentsOf: other.diagnostics)
    }

    /// `names` and `classes` must have the same length; the last element of each is the resource.
    public func value(names: [String], classes: [String]) -> String? {
        guard names.count == classes.count, !names.isEmpty else { return nil }
        var best: (score: [Int], value: String)?
        for entry in entries {
            guard let score = Self.bestScore(
                entry,
                names: names,
                classes: classes
            ) else { continue }
            if best == nil || !Self.lessThan(score, best!.score) {
                best = (score, entry.value)
            }
        }
        return best?.value
    }

    private static func lessThan(_ left: [Int], _ right: [Int]) -> Bool {
        left.lexicographicallyPrecedes(right)
    }

    private static func bestScore(_ entry: Entry, names: [String], classes: [String]) -> [Int]? {
        let count = names.count
        var memo: [Int: [Int]?] = [:]

        // Best score vector for levels [level, count) with components [index...] still to match.
        func search(_ index: Int, _ level: Int) -> [Int]? {
            if index == entry.components.count {
                return level == count ? [] : nil
            }
            if level >= count { return nil }
            let key = index * (count + 1) + level
            if let cached = memo[key] { return cached }
            var best: [Int]?
            let isLast = index == entry.components.count - 1
            let component = entry.components[index]
            let tight = entry.tight[index]
            // A loose binding may skip levels; a tight one must match the next level.
            let candidates = tight ? [level] : Array(level..<count)
            for target in candidates {
                if isLast && target != count - 1 { continue }
                var kind = -1
                if component == "?" {
                    kind = 1
                } else if component == classes[target] {
                    kind = 2
                } else if component == names[target] {
                    kind = 3
                }
                if component == names[target] { kind = 3 }
                guard kind >= 0, let rest = search(index + 1, target + 1) else { continue }
                var vector = [Int](repeating: 0, count: target - level)
                vector.append(kind * 2 + (tight ? 1 : 0))
                vector.append(contentsOf: rest)
                if best == nil || best!.lexicographicallyPrecedes(vector) { best = vector }
            }
            memo[key] = .some(best)
            return best
        }
        return search(0, 0)
    }

    private static func parseEntry(_ specification: String, _ value: String) -> Entry? {
        var components: [String] = []
        var tight: [Bool] = []
        var current = ""
        var nextTight = true
        var sawBinding = false
        var malformedBinding = false
        func flush() {
            guard !current.isEmpty else { return }
            components.append(current)
            tight.append(nextTight)
            current = ""
            nextTight = true
            sawBinding = false
        }
        var escaping = false
        for character in specification {
            if escaping {
                current.append(character)
                escaping = false
                continue
            }
            if character == "\\" {
                escaping = true
                continue
            }
            switch character {
            case ".":
                if current.isEmpty {
                    if components.isEmpty && !sawBinding { nextTight = true }
                    else { malformedBinding = true }
                } else {
                    flush()
                    nextTight = true
                }
                sawBinding = true
            case "*":
                if current.isEmpty {
                    if components.isEmpty && !sawBinding { nextTight = false }
                    else { malformedBinding = true }
                } else {
                    flush()
                    nextTight = false
                }
                sawBinding = true
            case " ", "\t":
                continue
            default:
                current.append(character)
            }
        }
        if escaping { current.append("\\") }
        flush()
        guard !malformedBinding, !components.isEmpty else { return nil }
        return Entry(components: components, tight: tight, value: value)
    }

    /// Splits text into (specification, value) pairs, handling comments, continuations and escapes.
    private struct LogicalLine {
        let number: Int
        let specification: String?
        let value: String?
        let error: String?
    }

    private static func logicalLines(_ text: String) -> [LogicalLine] {
        var result: [LogicalLine] = []
        var joined: [String] = []
        var joinedNumbers: [Int] = []
        var pending = ""
        var pendingNumber = 1
        for (index, physical) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if pending.isEmpty { pendingNumber = index + 1 }
            let line = pending + physical
            var backslashes = 0
            for character in line.reversed() {
                if character == "\\" { backslashes += 1 } else { break }
            }
            if backslashes % 2 == 1 {
                pending = String(line.dropLast()) + "\u{0}"
                continue
            }
            pending = ""
            joined.append(line)
            // Preserve the start of a continued resource line for diagnostics.
            joinedNumbers.append(pendingNumber)
        }
        if !pending.isEmpty {
            joined.append(pending)
            joinedNumbers.append(pendingNumber)
        }

        for (offset, rawLine) in joined.enumerated() {
            let line = rawLine.replacingOccurrences(of: "\r", with: "")
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            guard !trimmed.isEmpty, trimmed.first != "!", trimmed.first != "#" else { continue }
            guard let colon = firstUnescapedColon(in: trimmed) else {
                result.append(LogicalLine(number: joinedNumbers[offset], specification: nil, value: nil,
                                          error: "missing ':' separator"))
                continue
            }
            let specification = String(trimmed[..<colon]).replacingOccurrences(of: "\u{0}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawValue = trimmed[trimmed.index(after: colon)...]
                .drop(while: { $0 == " " || $0 == "\t" })
            guard !specification.isEmpty else {
                result.append(LogicalLine(number: joinedNumbers[offset], specification: nil, value: nil,
                                          error: "empty resource name"))
                continue
            }
            result.append(LogicalLine(number: joinedNumbers[offset], specification: specification,
                                      value: unescape(String(rawValue)), error: nil))
        }
        return result
    }

    private static func firstUnescapedColon(in text: Substring) -> String.Index? {
        var escaping = false
        for index in text.indices {
            let character = text[index]
            if escaping {
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else if character == ":" {
                return index
            }
        }
        return nil
    }

    private static func unescape(_ value: String) -> String {
        var result = ""
        var characters = Array(value.replacingOccurrences(of: "\u{0}", with: ""))
        while let last = characters.last, last == " " || last == "\t" {
            // A trailing space is significant only when escaped.
            if characters.count >= 2, characters[characters.count - 2] == "\\" { break }
            characters.removeLast()
        }
        var index = 0
        while index < characters.count {
            let character = characters[index]
            guard character == "\\", index + 1 < characters.count else {
                result.append(character)
                index += 1
                continue
            }
            let next = characters[index + 1]
            switch next {
            case "n": result.append("\n"); index += 2
            case "t": result.append("\t"); index += 2
            case "\\": result.append("\\"); index += 2
            case " ": result.append(" "); index += 2
            case "0"..."7":
                var digits = ""
                var cursor = index + 1
                while cursor < characters.count, digits.count < 3,
                      ("0"..."7").contains(characters[cursor]) {
                    digits.append(characters[cursor])
                    cursor += 1
                }
                if digits.count == 3, let code = UInt32(digits, radix: 8),
                   let scalar = Unicode.Scalar(code) {
                    result.unicodeScalars.append(scalar)
                    index = cursor
                } else {
                    result.append(character)
                    index += 1
                }
            default:
                result.append(character)
                index += 1
            }
        }
        return result
    }
}
