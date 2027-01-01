import DtTermWideChar
import Foundation

extension TerminalBuffer {
    /// A row counted from the oldest line of the history.
    private func absoluteLine(_ row: Int) -> [TerminalCell]? {
        guard row >= 0, row < scrollback.count + cells.count else { return nil }
        guard row < scrollback.count else { return cells[row - scrollback.count] }
        let line = scrollback[row].cells
        return line.count < columns ? line + repeatElement(blank, count: columns - line.count) : line
    }

    public func visibleLine(_ row: Int, scrollbackOffset: Int = 0) -> [TerminalCell] {
        guard row >= 0, row < rows else { return [] }
        return absoluteLine(scrollback.count - min(scrollback.count, max(0, scrollbackOffset)) + row) ?? []
    }

    /// The characters of `cell`; "" for the second half of a wide one.
    public func text(of cell: TerminalCell) -> String { clusters.text(cell.glyph) }

    /// Adds the characters of `cell` to `bytes` as UTF-8, without a String.
    public func appendText(of cell: TerminalCell, to bytes: inout [UInt8]) {
        if cell.glyph < 0x80 {
            if cell.glyph != 0 { bytes.append(UInt8(cell.glyph)) }
        } else if cell.glyph & TerminalCell.clusterFlag == 0, let scalar = UnicodeScalar(cell.glyph) {
            bytes.append(contentsOf: UTF8.encode(scalar)!)
        } else {
            bytes.append(contentsOf: text(of: cell).utf8)
        }
    }

    public mutating func clearScrollback() { scrollback.removeAll() }

    public func wordRange(at absoluteRow: Int, column: Int) -> (start: (column: Int, row: Int), end: (column: Int, row: Int))? {
        guard let row = absoluteLine(absoluteRow), row.indices.contains(column) else { return nil }
        func isWord(_ cell: TerminalCell) -> Bool {
            guard let scalar = text(of: cell).unicodeScalars.first else { return false }
            // Paths and addresses are one word.
            return CharacterSet.alphanumerics.contains(scalar) || "_-./~:@%+=&?#".unicodeScalars.contains(scalar)
        }
        let kind = isWord(row[column])
        var left = column, right = column
        while left > 0 && isWord(row[left - 1]) == kind { left -= 1 }
        while right + 1 < row.count && isWord(row[right + 1]) == kind { right += 1 }
        return ((left, absoluteRow), (right, absoluteRow))
    }

    public func lineRange(at absoluteRow: Int) -> (start: (column: Int, row: Int), end: (column: Int, row: Int))? {
        guard absoluteRow >= 0, absoluteRow < scrollback.count + rows else { return nil }
        return ((0, absoluteRow), (columns - 1, absoluteRow))
    }

    /// Whether the text of the row goes on in the next one.
    private func isWrapped(_ row: Int) -> Bool {
        row < scrollback.count ? scrollback[row].isWrapped : wrappedRows[row - scrollback.count]
    }

    /// The selected text. A long line that takes several rows stays one line;
    /// the empty end of a row is no text.
    public func text(from start: (column: Int, row: Int), to end: (column: Int, row: Int)) -> String {
        let a = (row: start.row, column: start.column), b = (row: end.row, column: end.column)
        let first = a.row < b.row || (a.row == b.row && a.column <= b.column) ? a : b
        let last = first.row == a.row && first.column == a.column ? b : a
        guard first.row >= 0, last.row < scrollback.count + cells.count else { return "" }
        var output = ""
        for row in first.row...last.row {
            let low = row == first.row ? first.column : 0
            let high = row == last.row ? last.column : columns - 1
            let goesOn = isWrapped(row)
            let line = absoluteLine(row) ?? []
            var end = min(line.count, high + 1)
            if !goesOn, line[min(max(0, end), line.count)...].allSatisfy({ $0.glyph == 0x20 }) { while end > low, line[end - 1].glyph == 0x20 { end -= 1 } }
            for column in max(0, low)..<max(0, low, end) { output += text(of: line[column]) }
            if row != last.row, !goesOn { output += "\n" }
        }
        return output
    }
}
