// The reader of `*.dt` files (DtSvc DbReader.c).

import Foundation

public struct DatabaseField: Equatable, Sendable {
    public var name: String
    public var value: String
}

/// One `ACTION name { … }`, `DATA_CRITERIA name { … }` or
/// `DATA_ATTRIBUTES name { … }`, with variables already replaced.
public struct DatabaseRecord: Equatable, Sendable {
    public var kind: String
    public var name: String
    public var fields: [DatabaseField]
    public var file: String
    public var line: Int

    public subscript(_ name: String) -> String? { fields.first { $0.name == name }?.value }
}

/// Something wrong in a file; the rest of the database is still used.
public struct DatabaseDiagnostic: Equatable, Sendable, CustomStringConvertible {
    public var file: String
    public var line: Int
    public var message: String
    public var description: String { line > 0 ? "\(file):\(line): \(message)" : "\(file): \(message)" }
}

public struct DatabaseReader {
    public static let version = "1.0"
    public private(set) var records: [DatabaseRecord] = []
    public private(set) var diagnostics: [DatabaseDiagnostic] = []

    private let kinds: Set<String>
    private let environment: Environment

    public init(kinds: Set<String>, environment: Environment) {
        self.kinds = kinds
        self.environment = environment
    }

    public mutating func read(file: String) {
        guard let data = FileManager.default.contents(atPath: file) else {
            diagnostics.append(DatabaseDiagnostic(file: file, line: 0, message: "cannot be read"))
            return
        }
        // Old files are in Latin-1.
        read(String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? "", file: file)
    }

    public mutating func read(_ text: String, file: String) {
        var variables: [String: String] = [:]
        var current: DatabaseRecord?
        var open = false, rejected = false, isFirst = true
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).makeIterator()
        var number = 0

        while let physical = lines.next() {
            number += 1
            let start = number
            var line = String(physical.drop(while: \.isBlank))
            if line.isEmpty || line.hasPrefix("#") { continue }
            var broken = false
            while line.endsWithContinuation {
                line.removeLast()
                guard let next = lines.next() else { break }
                number += 1
                let rest = next.drop(while: \.isBlank)
                if current != nil, String(rest).trimmedBlanks == "}" {
                    broken = true
                    break
                }
                line += rest
            }
            if broken, let record = current {
                report(file, start, "\(record.kind) \(record.name): the last field is not finished; ignored")
                current = nil
                continue
            }

            let (word, value) = line.keywordAndValue
            if word == "set" {
                guard let (name, content) = assignment(value) else {
                    report(file, start, "invalid assignment \"\(line)\"")
                    continue
                }
                if name == "DtDbVersion" {
                    guard isFirst, expand(content, variables) == Self.version else {
                        report(file, start, "unsupported or misplaced DtDbVersion; the rest of the file is ignored")
                        return
                    }
                }
                variables[name] = content
                isFirst = false
                continue
            }
            isFirst = false

            guard var record = current else {
                // Anything that is not one of our records is skipped.
                if kinds.contains(word), !value.isEmpty {
                    current = DatabaseRecord(kind: word, name: expand(value, variables), fields: [], file: file, line: start)
                    open = false
                    rejected = false
                }
                continue
            }
            if !open {
                if word == "{" {
                    open = true
                } else {
                    report(file, start, "\(record.kind) \(record.name): \"{\" expected; ignored")
                    current = nil
                }
            } else if word == "{" {
                if !rejected { report(file, start, "\(record.kind) \(record.name): \"{\" inside a record; ignored") }
                rejected = true
            } else if word == "}" {
                if !rejected { records.append(record) }
                current = nil
            } else {
                record.fields.append(DatabaseField(name: word, value: expand(value, variables)))
                current = record
            }
        }
        if let record = current {
            report(file, record.line, "\(record.kind) \(record.name): not finished at the end of the file; ignored")
        }
    }

    private mutating func report(_ file: String, _ line: Int, _ message: String) {
        diagnostics.append(DatabaseDiagnostic(file: file, line: line, message: message))
    }

    private func assignment(_ text: String) -> (String, String)? {
        guard let equals = text.firstIndex(of: "=") else { return nil }
        let name = String(text[..<equals]).trimmedBlanks
        guard !name.isEmpty, name.unicodeScalars.allSatisfy(\.isVariableName) else { return nil }
        return (name, String(text[text.index(after: equals)...]).trimmedBlanks)
    }

    private func expand(_ text: String, _ variables: [String: String]) -> String {
        Self.dropBackslashes(replaceVariables(text, variables, depth: 0))
    }

    /// `$NAME` and `${NAME}`: what the file set, then the environment, else
    /// nothing. `\$` stays for `dropBackslashes`. `$1`, `$?` and the like
    /// belong to a shell and are kept.
    private func replaceVariables(_ text: String, _ variables: [String: String], depth: Int) -> String {
        guard depth < 20, text.contains("$") else { return text }
        let scalars = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView(), i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == "\\", i + 1 < scalars.count {
                result.append(c)
                result.append(scalars[i + 1])
                i += 2
                continue
            }
            let braced = c == "$" && i + 1 < scalars.count && scalars[i + 1] == "{"
            let start = i + (braced ? 2 : 1)
            var end = start
            while end < scalars.count, scalars[end].isVariableName { end += 1 }
            guard c == "$", end > start, !("0"..."9" ~= scalars[start]),
                  !braced || (end < scalars.count && scalars[end] == "}") else {
                result.append(c)
                i += 1
                continue
            }
            let name = String(String.UnicodeScalarView(scalars[start..<end]))
            let value = variables[name] ?? environment[name] ?? ""
            result.append(contentsOf: replaceVariables(value, variables, depth: depth + 1).unicodeScalars)
            i = braced ? end + 1 : end
        }
        return String(result)
    }

    static func dropBackslashes(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var result = String.UnicodeScalarView(), escaped = false
        for c in text.unicodeScalars {
            if !escaped, c == "\\" { escaped = true; continue }
            escaped = false
            result.append(c)
        }
        return String(result)
    }
}

// MARK: - text

extension Character {
    var isBlank: Bool { self == " " || self == "\t" }
}

extension Unicode.Scalar {
    var isVariableName: Bool {
        switch self {
        case "a"..."z", "A"..."Z", "0"..."9", "_": true
        default: false
        }
    }
}

extension String {
    /// A backslash at the end that is not itself escaped.
    var endsWithContinuation: Bool {
        utf8.last == UInt8(ascii: "\\") && utf8.reversed().prefix { $0 == UInt8(ascii: "\\") }.count % 2 == 1
    }

    var trimmedBlanks: String {
        guard let first = firstIndex(where: { !$0.isBlank }), let last = lastIndex(where: { !$0.isBlank }) else { return "" }
        return String(self[first...last])
    }

    /// The first word and the rest, without the blanks around it.
    var keywordAndValue: (String, String) {
        let end = firstIndex(where: \.isBlank) ?? endIndex
        return (String(self[..<end]), String(self[end...]).trimmedBlanks)
    }
}
