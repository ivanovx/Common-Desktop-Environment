import Foundation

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
