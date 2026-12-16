import Foundation

public enum TextAlignment: String, Sendable, CaseIterable { case left, right, justify, center }

/// Настройките на Format > Settings. В DtEditor подразбиращите се стойности са ляво поле 1 и дясно 72
/// (колони, броени от 1) – предположение, защото диалогът не е част от получения код.
public struct FormatSettings: Equatable, Sendable {
    public var leftMargin = 1
    public var rightMargin = 72
    public var alignment: TextAlignment = .left
    public init(leftMargin: Int = 1, rightMargin: Int = 72, alignment: TextAlignment = .left) {
        self.leftMargin = leftMargin; self.rightMargin = rightMargin; self.alignment = alignment
    }
}

public enum TextFormatter {
    /// Пренарежда един абзац (редове без празни редове между тях).
    public static func reflow(_ paragraph: String, _ s: FormatSettings) -> String {
        let words = paragraph.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        guard !words.isEmpty else { return "" }
        let left = max(1, s.leftMargin)
        let width = max(1, s.rightMargin - left + 1)
        let indent = String(repeating: " ", count: left - 1)

        var rows: [[String]] = [[]]
        var used = 0
        for w in words {
            let len = w.unicodeScalars.count
            if rows[rows.count - 1].isEmpty { rows[rows.count - 1].append(w); used = len }
            else if used + 1 + len <= width { rows[rows.count - 1].append(w); used += 1 + len }
            else { rows.append([w]); used = len }
        }

        var out: [String] = []
        for (i, row) in rows.enumerated() {
            let plain = row.joined(separator: " ")
            let len = plain.unicodeScalars.count
            let isLast = i == rows.count - 1
            switch s.alignment {
            case .left:
                out.append(indent + plain)
            case .right:
                out.append(indent + String(repeating: " ", count: max(0, width - len)) + plain)
            case .center:
                out.append(indent + String(repeating: " ", count: max(0, (width - len) / 2)) + plain)
            case .justify:
                if isLast || row.count == 1 { out.append(indent + plain); break }
                let gaps = row.count - 1
                let extra = width - row.reduce(0) { $0 + $1.unicodeScalars.count }
                var line = ""
                for (k, w) in row.enumerated() {
                    line += w
                    if k < gaps { line += String(repeating: " ", count: extra / gaps + (k < extra % gaps ? 1 : 0)) }
                }
                out.append(indent + line)
            }
        }
        return out.joined(separator: "\n")
    }

    /// Пренарежда целия текст абзац по абзац; празните редове се запазват.
    public static func reflowAll(_ text: String, _ s: FormatSettings) -> String {
        var result: [String] = []
        var para: [String] = []
        func flush() { if !para.isEmpty { result.append(reflow(para.joined(separator: "\n"), s)); para = [] } }
        for line in text.components(separatedBy: "\n") {
            if line.allSatisfy({ $0 == " " || $0 == "\t" }) { flush(); result.append("") }
            else { para.append(line) }
        }
        flush()
        return result.joined(separator: "\n")
    }
}

extension TextDocument {
    /// Диапазон на абзаца около позицията; ако е върху празен ред – следващият абзац.
    public func paragraphRange(at pos: Int) -> Range<Int>? {
        func blank(_ lineStartPos: Int) -> Bool {
            scalars[lineStartPos..<lineEnd(lineStartPos)].allSatisfy { $0 == " " || $0 == "\t" }
        }
        var start = lineStart(pos)
        while blank(start) {
            let e = lineEnd(start)
            if e >= count { return nil }
            start = e + 1
        }
        while start > 0 {
            let prev = lineStart(start - 1)
            if blank(prev) { break }
            start = prev
        }
        var end = lineEnd(start)
        while end < count {
            let next = end + 1
            if blank(next) { break }
            end = lineEnd(next)
        }
        return start..<end
    }

    /// Format > Paragraph. Връща false, ако няма абзац или документът е само за четене.
    @discardableResult
    public func formatParagraph(_ s: FormatSettings = FormatSettings()) -> Bool {
        guard let r = paragraphRange(at: cursor) else { return false }
        let new = TextFormatter.reflow(String(String.UnicodeScalarView(scalars[r])), s)
        return apply(location: r.lowerBound, removeLength: r.count, insert: Array(new.unicodeScalars),
                     kind: .other, cursorAfter: r.lowerBound)
    }

    /// Format > All.
    @discardableResult
    public func formatAll(_ s: FormatSettings = FormatSettings()) -> Bool {
        let new = TextFormatter.reflowAll(text, s)
        guard new != text else { return false }
        return apply(location: 0, removeLength: count, insert: Array(new.unicodeScalars), kind: .other, cursorAfter: 0)
    }
}
