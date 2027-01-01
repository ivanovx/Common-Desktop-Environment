import DtTermWideChar
import Foundation

extension TerminalBuffer {
    mutating func lineFeed() {
        lastGraphemePosition = nil
        wrapPending = false
        if cursorRow == scrollBottom { scrollUp() }
        else { cursorRow = min(rows - 1, cursorRow + 1) }
    }

    mutating func reverseIndex() {
        wrapPending = false
        if cursorRow == scrollTop { scrollDown() }
        else { cursorRow = max(0, cursorRow - 1) }
    }

    mutating func scrollUp(_ amount: Int = 1) {
        // After as many lines as there are rows nothing but blank ones follow.
        for _ in 0..<min(max(0, amount), rows) {
            var row = cells.remove(at: scrollTop)
            let isWrapped = wrappedRows.remove(at: scrollTop)
            if scrollTop == 0 && alternate == nil { scrollback.append(row, isWrapped: isWrapped, blank: blank) }
            clear(&row)
            cells.insert(row, at: scrollBottom); wrappedRows.insert(false, at: scrollBottom)
        }
    }

    /// Makes `row` blank in its own memory.
    private func clear(_ row: inout [TerminalCell]) {
        let fill = erased
        guard row.count == columns else { return row = blankRow(columns) }
        row.withUnsafeMutableBufferPointer { $0.update(repeating: fill) }
    }

    mutating func scrollDown(_ amount: Int = 1) {
        for _ in 0..<min(max(0, amount), rows) {
            cells.remove(at: scrollBottom); wrappedRows.remove(at: scrollBottom)
            cells.insert(blankRow(columns), at: scrollTop); wrappedRows.insert(false, at: scrollTop)
        }
    }

    /// SGR 0.
    mutating func resetPen() {
        pen = blank
    }

    mutating func eraseDisplay(_ mode: Int) {
        if mode == 2 || mode == 3 {
            cells = Array(repeating: blankRow(columns), count: rows)
            wrappedRows = Array(repeating: false, count: rows)
            if mode == 3 { clearScrollback() }
            return
        }
        if mode == 0 {
            eraseLine(0); if cursorRow + 1 < rows { for row in (cursorRow + 1)..<rows { cells[row] = blankRow(columns); wrappedRows[row] = false } }
        } else if mode == 1 {
            if cursorRow > 0 { for row in 0..<cursorRow { cells[row] = blankRow(columns); wrappedRows[row] = false } }; eraseLine(1)
        }
    }

    mutating func eraseLine(_ mode: Int) {
        let range: Range<Int>
        switch mode { case 1: range = 0..<(cursorColumn + 1); case 2: range = 0..<columns; default: range = cursorColumn..<columns }
        for index in range where index < columns { cells[cursorRow][index] = erased }
        // Without its end the line does not go on in the next one.
        if mode != 1 { wrappedRows[cursorRow] = false }
        wrapPending = false
        normalizeWideCells(in: &cells[cursorRow])
    }

    mutating func eraseCharacters(_ amount: Int) {
        for column in cursorColumn..<min(columns, cursorColumn + max(1, amount)) { cells[cursorRow][column] = erased }
        normalizeWideCells(in: &cells[cursorRow])
    }

    mutating func insertCharacters(_ amount: Int) {
        let count = min(columns - cursorColumn, max(1, amount))
        cells[cursorRow].insert(contentsOf: Array(repeating: erased, count: count), at: cursorColumn)
        cells[cursorRow] = Array(cells[cursorRow].prefix(columns))
        normalizeWideCells(in: &cells[cursorRow])
    }

    mutating func deleteCharacters(_ amount: Int) {
        let count = min(columns - cursorColumn, max(1, amount))
        cells[cursorRow].removeSubrange(cursorColumn..<(cursorColumn + count))
        cells[cursorRow].append(contentsOf: repeatElement(erased, count: count))
        normalizeWideCells(in: &cells[cursorRow])
    }

    mutating func insertLines(_ amount: Int) {
        guard (scrollTop...scrollBottom).contains(cursorRow) else { return }
        for _ in 0..<min(max(1, amount), rows) {
            cells.insert(blankRow(columns), at: cursorRow); cells.remove(at: scrollBottom + 1)
            wrappedRows.insert(false, at: cursorRow); wrappedRows.remove(at: scrollBottom + 1)
        }
    }

    mutating func deleteLines(_ amount: Int) {
        guard (scrollTop...scrollBottom).contains(cursorRow) else { return }
        for _ in 0..<min(max(1, amount), rows) {
            cells.remove(at: cursorRow); cells.insert(blankRow(columns), at: scrollBottom)
            wrappedRows.remove(at: cursorRow); wrappedRows.insert(false, at: scrollBottom)
        }
    }

    mutating func saveCursor() {
        savedCursor = (cursorColumn, cursorRow)
        savedPen = pen
    }

    mutating func restoreCursor() {
        cursorColumn = min(columns - 1, savedCursor.column); cursorRow = min(rows - 1, savedCursor.row)
        pen = savedPen
        wrapPending = false
    }

    mutating func switchAlternate(_ enabled: Bool) {
        if enabled, alternate == nil {
            saveCursor(); alternate = cells; alternateWrappedRows = wrappedRows
            cells = Array(repeating: blankRow(columns), count: rows); wrappedRows = Array(repeating: false, count: rows)
            cursorColumn = 0; cursorRow = 0
        } else if !enabled, let saved = alternate {
            cells = saved; alternate = nil
            if let alternateWrappedRows { wrappedRows = alternateWrappedRows }
            self.alternateWrappedRows = nil
            // The window may have changed its size in between.
            let size = (columns: columns, rows: rows)
            columns = saved.first?.count ?? columns; rows = saved.count
            restoreCursor()
            if size.columns != columns || size.rows != rows { reflow(columns: size.columns, rows: size.rows) }
        }
    }

    mutating func reset() {
        resetPen()
        cells = Array(repeating: blankRow(columns), count: rows); cursorColumn = 0; cursorRow = 0
        savedCursor = (0, 0); savedPen = pen
        cursorVisible = true
        applicationCursorKeys = false; applicationKeypad = false; bracketedPaste = false
        mouseTrackingMode = 0; mouseSGR = false; autoWrap = true; originMode = false; insertMode = false
        decGraphicsG0 = false; decGraphicsG1 = false; useG1 = false
        lastGraphemePosition = nil
        scrollTop = 0; scrollBottom = rows - 1; clearScrollback()
        wrappedRows = Array(repeating: false, count: rows); alternate = nil; alternateWrappedRows = nil
        wrapPending = false; responseBytes.removeAll()
    }

    func blankRow(_ count: Int) -> [TerminalCell] { Array(repeating: erased, count: count) }
}
