import DtTermWideChar
import Foundation

extension TerminalBuffer {
    public mutating func resize(columns: Int, rows: Int) {
        let newColumns = max(2, columns), newRows = max(2, rows)
        guard newColumns != self.columns || newRows != self.rows else { return }
        let oldColumns = self.columns
        if alternate == nil { reflow(columns: newColumns, rows: newRows) } else { crop(columns: newColumns, rows: newRows) }
        lastGraphemePosition = nil
        tabStops = Set(tabStops.filter { $0 < newColumns })
        if newColumns > oldColumns { tabStops.formUnion(stride(from: ((oldColumns + 7) / 8) * 8, to: newColumns, by: 8)) }
    }

    /// The alternate screen belongs to a full-screen program, which draws it
    /// anew; the saved screen is reflowed when it comes back.
    private mutating func crop(columns newColumns: Int, rows newRows: Int) {
        let dropped = max(0, cursorRow - newRows + 1)
        cells = cells.dropFirst(dropped).prefix(newRows).map { row in
            var row = Array(row.prefix(newColumns)) + repeatElement(blank, count: max(0, newColumns - row.count))
            normalizeWideCells(in: &row)
            return row
        }
        while cells.count < newRows { cells.append(blankRow(newColumns)) }
        wrappedRows = Array(repeating: false, count: newRows)
        columns = newColumns; rows = newRows
        cursorRow -= dropped; cursorColumn = min(newColumns - 1, cursorColumn)
        scrollTop = 0; scrollBottom = newRows - 1; wrapPending = false
    }

    mutating func reflow(columns newColumns: Int, rows newRows: Int) {
        let allRows = (0..<scrollback.count).map { scrollback[$0].cells } + cells
        let softWraps = (0..<scrollback.count).map { scrollback[$0].isWrapped } + wrappedRows
        let cursorAbsoluteRow = scrollback.count + cursorRow
        var records: [([TerminalCell], Int?)] = []
        var paragraph: [TerminalCell] = []
        var paragraphCursor: Int?
        for index in allRows.indices {
            if index == cursorAbsoluteRow { paragraphCursor = paragraph.count + cursorColumn }
            paragraph.append(contentsOf: allRows[index])
            if !softWraps.indices.contains(index) || !softWraps[index] {
                var required = paragraph.count
                while required > 0 && paragraph[required - 1] == blank { required -= 1 }
                if let paragraphCursor { required = max(required, paragraphCursor + 1) }
                records.append((Array(paragraph.prefix(required)), paragraphCursor))
                paragraph.removeAll(keepingCapacity: true); paragraphCursor = nil
            }
        }
        if !paragraph.isEmpty { records.append((paragraph, paragraphCursor)) }

        var rebuilt: [[TerminalCell]] = []
        var rebuiltWraps: [Bool] = []
        var newCursorAbsolute = 0
        var newCursorColumn = 0
        var foundCursor = false
        for (record, cursorOffset) in records {
            if record.isEmpty {
                rebuilt.append(blankRow(newColumns)); rebuiltWraps.append(false)
                if cursorOffset != nil { newCursorAbsolute = rebuilt.count - 1; newCursorColumn = 0; foundCursor = true }
                continue
            }
            var offset = 0
            while offset < record.count {
                var length = min(newColumns, record.count - offset)
                if length > 0, offset + length < record.count,
                   record[offset + length - 1].width == 2 { length -= 1 }
                if length == 0 { length = min(2, record.count - offset) }
                var row = Array(record[offset..<(offset + length)])
                if row.count < newColumns { row.append(contentsOf: repeatElement(blank, count: newColumns - row.count)) }
                normalizeWideCells(in: &row)
                rebuilt.append(row)
                let more = offset + length < record.count
                rebuiltWraps.append(more)
                if let cursorOffset, !foundCursor,
                   (cursorOffset < offset + length || (!more && cursorOffset <= offset + length)) {
                    newCursorAbsolute = rebuilt.count - 1
                    newCursorColumn = min(newColumns - 1, max(0, cursorOffset - offset))
                    if row[newCursorColumn].width == 0 { newCursorColumn = max(0, newCursorColumn - 1) }
                    foundCursor = true
                }
                offset += length
            }
        }
        // Empty rows below the cursor must not push the text into the history.
        while rebuilt.count > newRows, rebuilt.count - 1 > newCursorAbsolute, rebuilt.last == blankRow(newColumns) {
            rebuilt.removeLast(); rebuiltWraps.removeLast()
        }
        while rebuilt.count < newRows { rebuilt.insert(blankRow(newColumns), at: 0); rebuiltWraps.insert(false, at: 0); if foundCursor { newCursorAbsolute += 1 } }
        let historyCount = max(0, rebuilt.count - newRows)
        let history = (0..<historyCount).map { Scrollback.Line(rebuilt[$0], isWrapped: rebuiltWraps[$0], blank: blank) }
        newCursorAbsolute = max(0, newCursorAbsolute - scrollback.replace(with: history[...]))
        cells = Array(rebuilt.suffix(newRows)); wrappedRows = Array(rebuiltWraps.suffix(newRows))
        columns = newColumns; rows = newRows
        let visibleCursor = max(0, min(newRows - 1, newCursorAbsolute - scrollback.count))
        cursorRow = visibleCursor; cursorColumn = min(newColumns - 1, newCursorColumn)
        scrollTop = 0; scrollBottom = newRows - 1; wrapPending = false
    }

    func normalizeWideCells(in row: inout [TerminalCell]) {
        for column in row.indices {
            if row[column].width == 0 && (column == 0 || row[column - 1].width != 2) { row[column] = blank }
            if row[column].width == 2 {
                if column + 1 >= row.count { row[column] = blank }
                else { row[column + 1] = .continuation(of: row[column]) }
            }
        }
    }
}
