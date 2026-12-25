import Foundation

/// An XPG message source file (.msg, .tmsg), as gencat(1) reads it:
/// "$set n", "$ comment", "$quote c", "n text" with escapes and lines
/// that continue after a backslash. Only what CDE's files use.
public struct MessageSource {
    /// Messages by set and number.
    public private(set) var messages: [Int: [Int: String]] = [:]

    public init(_ text: String) {
        var set = 1
        var quote: Character?
        // "\r\n" is one Character in Swift: split on both kinds of line end.
        var lines = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : String($0) }[...]
        while let first = lines.popFirst() {
            var line = first
            // A backslash at the end joins the next line.
            while line.hasSuffix("\\") && !line.hasSuffix("\\\\"), let next = lines.popFirst() {
                line = String(line.dropLast()) + "\n\u{0}" + next
            }
            if line.hasPrefix("$") {
                let words = line.dropFirst().split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                switch words.first {
                case "set": set = words.count > 1 ? Int(words[1].prefix { $0.isNumber }) ?? set : set
                case "quote": quote = words.count > 1 ? words[1].first : nil
                case "delset": if words.count > 1, let n = Int(words[1].prefix { $0.isNumber }) { messages[n] = nil }
                default: break
                }
                continue
            }
            let digits = line.prefix { $0.isNumber }
            guard let number = Int(digits) else { continue }
            var rest = line.dropFirst(digits.count)
            guard let separator = rest.first, separator == " " || separator == "\t" else {
                // A number alone removes the message.
                if rest.isEmpty { messages[set]?[number] = nil }
                continue
            }
            rest = rest.dropFirst()
            messages[set, default: [:]][number] = MessageSource.decode(String(rest), quote: quote)
        }
    }

    public func message(_ number: Int, set: Int = 1) -> String? { messages[set]?[number] }

    /// The escapes of gencat; "\n\0" marks where a continued line was joined.
    static func decode(_ raw: String, quote: Character?) -> String {
        var chars = Array(raw.replacingOccurrences(of: "\n\u{0}", with: "\u{0}"))
        if let quote, chars.first == quote {
            chars.removeFirst()
            // The text ends at the closing quote that is not escaped.
            var i = 0, end = chars.count
            while i < chars.count {
                if chars[i] == "\\" { i += 2; continue }
                if chars[i] == quote { end = i; break }
                i += 1
            }
            chars = Array(chars[..<min(end, chars.count)])
        }
        var out = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\u{0}" { i += 1; continue }
            guard c == "\\", i + 1 < chars.count else { out.append(c); i += 1; continue }
            let n = chars[i + 1]
            i += 2
            switch n {
            case "n": out.append("\n")
            case "t": out.append("\t")
            case "v": out.append("\u{0B}")
            case "b": out.append("\u{08}")
            case "r": out.append("\r")
            case "f": out.append("\u{0C}")
            case "\\": out.append("\\")
            case "0"..."7":
                var value = Int(String(n))!, k = 1
                while k < 3, i < chars.count, let d = Int(String(chars[i])), d < 8 { value = value * 8 + d; i += 1; k += 1 }
                if let u = Unicode.Scalar(value) { out.unicodeScalars.append(u) }
            default: out.append(n)
            }
        }
        return out
    }
}

/// merge (localized/util/merge.c): replaces "%|nls-N-comment|" in a
/// template with message N of set 1, from the primary file or else the
/// default one.
public enum MessageMerge {
    public struct Failure: Error, CustomStringConvertible {
        public var description: String
    }

    public static func merge(_ template: String, primary: MessageSource?, fallback: MessageSource? = nil,
                             missing: (Int) -> Void = { _ in }) throws -> String {
        var out = ""
        var rest = Substring(template)
        var line = 1
        while let start = rest.range(of: "%|nls-") {
            let before = rest[..<start.lowerBound]
            out += before
            line += before.filter { $0 == "\n" }.count
            var after = rest[start.upperBound...]
            let digits = after.prefix { $0.isNumber }
            after = after.dropFirst(digits.count)
            guard after.first == "-" else {
                throw Failure(description: (after.first == nil || after.first == "\n" ? "Unterminated" : "Bad character in")
                              + " NLS sequence. [Line \(line) in Template file]")
            }
            guard let close = after.firstIndex(where: { $0 == "|" || $0 == "\n" }), after[close] == "|" else {
                throw Failure(description: "Unterminated NLS sequence. [Line \(line) in Template file]")
            }
            let number = Int(digits) ?? 0
            if let text = primary?.message(number) ?? fallback?.message(number) {
                out += text
            } else {
                out += "....Missing message #\(number)"
                missing(number)
            }
            rest = after[after.index(after: close)...]
        }
        out += rest
        return out
    }
}
