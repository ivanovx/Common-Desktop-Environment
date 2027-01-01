import Foundation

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
