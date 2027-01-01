import Foundation

extension MwmConfiguration {
    /// Joins backslash continuations and drops legacy full-line comments.
    static func logicalLines(_ input: [PhysicalLine]) -> [Line] {
        var result: [Line] = []
        var pending = ""
        var pendingNumber = 0
        var pendingSource = "<string>"
        var continuing = false
        for physical in input {
            var line = physical.text.replacingOccurrences(of: "\r", with: "")
            if !continuing {
                pendingNumber = physical.number
                pendingSource = physical.source
            }
            let continuation = line.trimmingCharacters(in: .whitespaces).hasSuffix("\\")
            if continuation {
                let lastNonWhitespace = line.lastIndex(where: { !$0.isWhitespace })!
                line.remove(at: lastNonWhitespace)
                pending += line
                continuing = true
                continue
            }
            line = pending + line
            pending = ""
            continuing = false
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("!") || trimmed.hasPrefix("#") { continue }
            result.append(Line(source: pendingSource, number: pendingNumber, text: trimmed))
        }
        let trailing = pending.trimmingCharacters(in: .whitespaces)
        if !trailing.isEmpty {
            result.append(Line(source: pendingSource, number: pendingNumber, text: trailing))
        }
        return result
    }

    static func tokenize(_ line: String) -> [Token] {
        var tokens: [Token] = []
        var text = ""
        var start: String.Index?
        var quoted = false
        var inQuotes = false
        var escaped = false
        func flush() {
            if let start {
                tokens.append(Token(text: text, quoted: quoted, start: start))
            }
            text = ""
            start = nil
            quoted = false
        }
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            defer { index = line.index(after: index) }
            if escaped {
                text.append(character)
                escaped = false
            } else if character == "\\" {
                if start == nil { start = index }
                escaped = true
            } else if character == "\"" {
                if inQuotes {
                    inQuotes = false
                    flush()
                } else {
                    flush()
                    inQuotes = true
                    quoted = true
                    start = index
                }
            } else if character.isWhitespace && !inQuotes {
                flush()
            } else {
                if start == nil { start = index }
                text.append(character)
            }
        }
        flush()
        return tokens
    }

    static func expandIncludes(
        _ input: [PhysicalLine],
        baseDirectory: URL?,
        includeStack: Set<URL>,
        depth: Int
    ) -> (lines: [PhysicalLine], diagnostics: [String]) {
        var result: [PhysicalLine] = []
        var diagnostics: [String] = []
        var index = 0
        var blockDepth = 0
        while index < input.count {
            let line = input[index]
            index += 1
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            let isInclude = lower == "include" || lower.hasPrefix("include ") || lower.hasPrefix("include\t")
            guard blockDepth == 0, isInclude else {
                result.append(line)
                if trimmed == "{" { blockDepth += 1 }
                else if trimmed == "}" { blockDepth = max(0, blockDepth - 1) }
                else if trimmed.hasSuffix("{") { blockDepth += 1 }
                continue
            }

            var includePaths: [String] = []
            let inlinePath = trimmed.dropFirst("include".count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !inlinePath.isEmpty {
                if let pathToken = tokenize(inlinePath).first {
                    includePaths.append(pathToken.text)
                } else {
                    diagnostics.append("\(line.source):\(line.number): include is missing a filename")
                }
            } else {
                while index < input.count && isConfigurationCommentOrBlank(input[index].text) { index += 1 }
                guard index < input.count, input[index].text.trimmingCharacters(in: .whitespaces) == "{" else {
                    diagnostics.append("\(line.source):\(line.number): include block expected '{'")
                    continue
                }
                index += 1
                var closed = false
                while index < input.count {
                    let includeLine = input[index]
                    index += 1
                    let entry = includeLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if entry == "}" {
                        closed = true
                        break
                    }
                    guard !isConfigurationCommentOrBlank(includeLine.text) else { continue }
                    guard let pathToken = tokenize(entry).first else { continue }
                    includePaths.append(pathToken.text)
                }
                if !closed {
                    diagnostics.append("\(line.source):\(line.number): unterminated include block")
                }
            }
            guard !includePaths.isEmpty else {
                diagnostics.append("\(line.source):\(line.number): include block has no filenames")
                continue
            }
            for pathToken in includePaths {
                let expandedPath = expandEnvironmentPath(pathToken)
                let unresolvedURL = URL(fileURLWithPath: expandedPath, relativeTo: baseDirectory)
                let url = unresolvedURL.standardizedFileURL
                guard !expandedPath.isEmpty else {
                    diagnostics.append("\(line.source):\(line.number): include filename '\(pathToken)' expanded to an empty path")
                    continue
                }
                guard !includeStack.contains(url) else {
                    diagnostics.append("\(line.source):\(line.number): cyclic include '\(url.path)'")
                    continue
                }
                guard depth < 32 else {
                    diagnostics.append("\(line.source):\(line.number): include nesting limit exceeded at '\(url.path)'")
                    continue
                }
                let included: String
                do {
                    included = try String(contentsOf: url, encoding: .utf8)
                } catch {
                    diagnostics.append("\(line.source):\(line.number): cannot read include '\(url.path)': \(error.localizedDescription)")
                    continue
                }
                var nestedStack = includeStack
                nestedStack.insert(url)
                let nestedLines = included.components(separatedBy: .newlines).enumerated().map {
                    PhysicalLine(source: url.path, number: $0.offset + 1, text: $0.element)
                }
                let nested = expandIncludes(
                    nestedLines,
                    baseDirectory: baseDirectory,
                    includeStack: nestedStack,
                    depth: depth + 1
                )
                result.append(contentsOf: nested.lines)
                diagnostics.append(contentsOf: nested.diagnostics)
            }
        }
        return (result, diagnostics)
    }

    private static func isConfigurationCommentOrBlank(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("!") || trimmed.hasPrefix("#")
    }

    /// Matches the legacy _DtWmParseFilenameExpand behavior: `$NAME` is
    /// expanded through the next `$`, `/`, or end of token; undefined names vanish.
    private static func expandEnvironmentPath(_ path: String) -> String {
        let tildeExpanded = path.hasPrefix("~")
            ? UserHome.path + path.dropFirst()
            : path
        let characters = Array(tildeExpanded)
        var output = ""
        var index = 0
        while index < characters.count {
            guard characters[index] == "$" else {
                output.append(characters[index])
                index += 1
                continue
            }
            index += 1
            let start = index
            while index < characters.count, characters[index] != "$", characters[index] != "/" {
                index += 1
            }
            if start < index {
                output += ProcessInfo.processInfo.environment[String(characters[start..<index])] ?? ""
            } else {
                output.append("$")
            }
        }
        return output
    }
}
