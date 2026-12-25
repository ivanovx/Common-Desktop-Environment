import Foundation
import DtTermWideChar

public struct TerminalCell: Equatable, Sendable {
    public var text: String
    public var foreground: Int
    public var background: Int
    public var bold: Bool
    public var faint: Bool
    public var italic: Bool
    public var underline: Int
    public var inverse: Bool
    public var strike: Bool
    /// 0 marks the continuation column of a double-width glyph.
    public var width: Int
    public var scalar: UInt32 { text.unicodeScalars.first?.value ?? 32 }

    public init(text: String = " ", foreground: Int = 7, background: Int = 0,
                bold: Bool = false, faint: Bool = false, italic: Bool = false,
                underline: Int = 0, inverse: Bool = false, strike: Bool = false,
                width: Int = 1) {
        self.text = text; self.foreground = foreground; self.background = background
        self.bold = bold; self.faint = faint; self.italic = italic
        self.underline = underline; self.inverse = inverse; self.strike = strike
        self.width = width
    }
}

/// Stateful VT-style screen model. It accepts both complete Swift strings and
/// byte chunks, retaining partial UTF-8 sequences between PTY reads.
public struct TerminalBuffer: Sendable {
    public private(set) var columns: Int
    public private(set) var rows: Int
    public private(set) var cells: [[TerminalCell]]
    public private(set) var cursorColumn = 0
    public private(set) var cursorRow = 0
    public private(set) var title = "Terminal"
    public private(set) var cursorVisible = true
    public private(set) var applicationCursorKeys = false
    public private(set) var applicationKeypad = false
    public private(set) var bracketedPaste = false
    public private(set) var mouseTrackingMode = 0
    public private(set) var mouseSGR = false
    public private(set) var autoWrap = true
    public private(set) var originMode = false
    public private(set) var insertMode = false
    public private(set) var scrollback: [[TerminalCell]] = []
    public private(set) var responseBytes: [UInt8] = []
    public private(set) var bellCount = 0

    private enum ParseState: Sendable { case ground, escape, csi, osc, oscEscape, charset, hash, dcs, dcsEscape }
    private var parseState: ParseState = .ground
    private var csi = ""
    private var osc = ""
    private var charsetTarget: UInt32 = 0
    private var decGraphicsG0 = false
    private var decGraphicsG1 = false
    private var useG1 = false
    private var scrollTop = 0
    private var scrollBottom: Int
    private var wrappedRows: [Bool]
    private var scrollbackWrapped: [Bool] = []
    private var scrollbackLimit: Int
    private var savedCursor = (column: 0, row: 0)
    private var savedAttributes = TerminalCell()
    private var defaultForeground: Int
    private var defaultBackground: Int
    private var foreground = 7
    private var background = 0
    private var bold = false
    private var faint = false
    private var italic = false
    private var underline = 0
    private var inverse = false
    private var strike = false
    private var wrapPending = false
    private var lastGraphemePosition: (row: Int, column: Int)?
    private var tabStops: Set<Int>
    private var alternate: [[TerminalCell]]?
    private var alternateWrappedRows: [Bool]?
    private var utf8Pending: [UInt8] = []
    private var lastPrinted = " "

    public init(columns: Int = 80, rows: Int = 24, defaultForeground: Int = 7,
                defaultBackground: Int = 0, scrollbackLimit: Int = 10_000,
                applicationCursorKeys: Bool = false, applicationKeypad: Bool = false,
                autoWrap: Bool = true) {
        let safeColumns = max(2, columns), safeRows = max(2, rows)
        self.columns = safeColumns; self.rows = safeRows
        self.defaultForeground = defaultForeground; self.defaultBackground = defaultBackground
        self.scrollbackLimit = max(0, scrollbackLimit)
        self.applicationCursorKeys = applicationCursorKeys
        self.applicationKeypad = applicationKeypad
        self.autoWrap = autoWrap
        foreground = defaultForeground; background = defaultBackground
        savedAttributes = TerminalCell(foreground: defaultForeground, background: defaultBackground)
        scrollBottom = safeRows - 1
        let blank = TerminalCell(foreground: defaultForeground, background: defaultBackground)
        cells = Array(repeating: Array(repeating: blank, count: safeColumns), count: safeRows)
        wrappedRows = Array(repeating: false, count: safeRows)
        tabStops = Set(stride(from: 8, to: safeColumns, by: 8))
    }

    public mutating func resize(columns: Int, rows: Int) {
        let newColumns = max(2, columns), newRows = max(2, rows)
        reflow(columns: newColumns, rows: newRows)
        lastGraphemePosition = nil
        tabStops = Set(tabStops.filter { $0 < newColumns })
        if newColumns > self.columns { tabStops.formUnion(stride(from: ((self.columns / 8) + 1) * 8, to: newColumns, by: 8)) }
    }

    private mutating func reflow(columns newColumns: Int, rows newRows: Int) {
        let allRows = scrollback + cells
        let softWraps = scrollbackWrapped + wrappedRows
        let cursorAbsoluteRow = scrollback.count + cursorRow
        var records: [([TerminalCell], Int?)] = []
        var paragraph: [TerminalCell] = []
        var paragraphCursor: Int?
        for index in allRows.indices {
            if index == cursorAbsoluteRow { paragraphCursor = paragraph.count + cursorColumn }
            paragraph.append(contentsOf: allRows[index])
            if !softWraps.indices.contains(index) || !softWraps[index] {
                var required = paragraph.count
                while required > 0 && paragraph[required - 1] == blankCell(defaultForeground, defaultBackground) { required -= 1 }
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
                if row.count < newColumns { row.append(contentsOf: repeatElement(blankCell(defaultForeground, defaultBackground), count: newColumns - row.count)) }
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
        while rebuilt.count < newRows { rebuilt.insert(blankRow(newColumns), at: 0); rebuiltWraps.insert(false, at: 0); if foundCursor { newCursorAbsolute += 1 } }
        let historyCount = max(0, rebuilt.count - newRows)
        scrollback = Array(rebuilt.prefix(historyCount)); scrollbackWrapped = Array(rebuiltWraps.prefix(historyCount))
        if scrollback.count > scrollbackLimit {
            let excess = scrollback.count - scrollbackLimit
            scrollback.removeFirst(excess); scrollbackWrapped.removeFirst(excess)
            newCursorAbsolute = max(0, newCursorAbsolute - excess)
        }
        cells = Array(rebuilt.suffix(newRows)); wrappedRows = Array(rebuiltWraps.suffix(newRows))
        columns = newColumns; rows = newRows
        let visibleCursor = max(0, min(newRows - 1, newCursorAbsolute - scrollback.count))
        cursorRow = visibleCursor; cursorColumn = min(newColumns - 1, newCursorColumn)
        scrollTop = 0; scrollBottom = newRows - 1; wrapPending = false
    }

    private func normalizeWideCells(in row: inout [TerminalCell]) {
        for column in row.indices {
            if row[column].width == 0 && (column == 0 || row[column - 1].width != 2) { row[column] = blankCell(defaultForeground, defaultBackground) }
            if row[column].width == 2 {
                if column + 1 >= row.count { row[column] = blankCell(defaultForeground, defaultBackground) }
                else { row[column + 1] = TerminalCell(text: "", foreground: row[column].foreground, background: row[column].background, width: 0) }
            }
        }
    }

    public mutating func feed(_ text: String) {
        for scalar in text.unicodeScalars { consume(scalar.value) }
    }

    public mutating func feed(bytes: [UInt8]) {
        utf8Pending.append(contentsOf: bytes)
        var consumed = 0
        while consumed < utf8Pending.count {
            let first = utf8Pending[consumed]
            if first < 0x80 {
                consume(UInt32(first)); consumed += 1; continue
            }
            let length: Int
            switch first {
            case 0xC2...0xDF: length = 2
            case 0xE0...0xEF: length = 3
            case 0xF0...0xF4: length = 4
            default: consume(0xFFFD); consumed += 1; continue
            }
            guard utf8Pending.count - consumed >= length else { break }
            let slice = utf8Pending[consumed..<(consumed + length)]
            if let string = String(bytes: slice, encoding: .utf8), let scalar = string.unicodeScalars.first {
                consume(scalar.value)
            } else { consume(0xFFFD) }
            consumed += length
        }
        if consumed > 0 { utf8Pending.removeFirst(consumed) }
    }

    public mutating func takeResponses() -> [UInt8] {
        defer { responseBytes.removeAll(keepingCapacity: true) }
        return responseBytes
    }

    public var historyRows: Int { scrollback.count }
    public var maximumScrollbackOffset: Int { scrollback.count }

    public func line(_ row: Int) -> [TerminalCell] { cells.indices.contains(row) ? cells[row] : [] }

    public func visibleLine(_ row: Int, scrollbackOffset: Int = 0) -> [TerminalCell] {
        guard row >= 0, row < rows else { return [] }
        let absolute = scrollback.count - min(scrollback.count, max(0, scrollbackOffset)) + row
        if absolute < scrollback.count { return scrollback[max(0, absolute)] }
        let screenRow = absolute - scrollback.count
        return cells.indices.contains(screenRow) ? cells[screenRow] : []
    }

    public mutating func clearScrollback() { scrollback.removeAll(); scrollbackWrapped.removeAll() }

    public func wordRange(at absoluteRow: Int, column: Int) -> (start: (column: Int, row: Int), end: (column: Int, row: Int))? {
        let allRows = scrollback + cells
        guard allRows.indices.contains(absoluteRow), allRows[absoluteRow].indices.contains(column) else { return nil }
        func isWord(_ cell: TerminalCell) -> Bool {
            guard let scalar = cell.text.unicodeScalars.first else { return false }
            return CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
        }
        let row = allRows[absoluteRow]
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

    /// Extracts the selected rectangle, preserving grapheme clusters and line breaks.
    public func text(from start: (column: Int, row: Int), to end: (column: Int, row: Int)) -> String {
        let a = (row: start.row, column: start.column), b = (row: end.row, column: end.column)
        let first = a.row < b.row || (a.row == b.row && a.column <= b.column) ? a : b
        let last = first.row == a.row && first.column == a.column ? b : a
        let allRows = scrollback + cells
        guard first.row >= 0, last.row < allRows.count else { return "" }
        var output = ""
        for row in first.row...last.row {
            let low = row == first.row ? first.column : 0
            let high = row == last.row ? last.column : columns - 1
            guard low < columns, high >= low else { continue }
            for column in max(0, low)...min(columns - 1, high) {
                let cell = allRows[row][column]
                if cell.width != 0 { output += cell.text }
            }
            if row != last.row { output += "\n" }
        }
        return output
    }

    private mutating func consume(_ value: UInt32) {
        switch parseState {
        case .ground:
            if value == 0x1b { lastGraphemePosition = nil; parseState = .escape }
            else if value == 0x9b { lastGraphemePosition = nil; csi = ""; parseState = .csi }
            else if value == 0x9d { lastGraphemePosition = nil; osc = ""; parseState = .osc }
            else if value == 0x0d { lastGraphemePosition = nil; cursorColumn = 0; wrapPending = false }
            else if value == 0x0a || value == 0x0b || value == 0x0c { lastGraphemePosition = nil; lineFeed() }
            else if value == 0x08 { lastGraphemePosition = nil; cursorColumn = max(0, cursorColumn - 1); wrapPending = false }
            else if value == 0x09 { lastGraphemePosition = nil; cursorColumn = min(columns - 1, (tabStops.filter { $0 > cursorColumn }.min() ?? (columns - 1))); wrapPending = false }
            else if value == 0x07 { bellCount &+= 1 }
            else if value == 0x0e { lastGraphemePosition = nil; useG1 = true }
            else if value == 0x0f { lastGraphemePosition = nil; useG1 = false }
            else if value >= 0x20 && value != 0x7f { put(value) }
            else { lastGraphemePosition = nil }
        case .escape:
            switch value {
            case 0x5b: csi = ""; parseState = .csi
            case 0x5d: osc = ""; parseState = .osc
            case 0x50: parseState = .dcs // Ignore DCS payloads through ST.
            case 0x23: parseState = .hash
            case 0x28, 0x29, 0x2a, 0x2b: charsetTarget = value; parseState = .charset
            case 0x37: saveCursor(); parseState = .ground
            case 0x38: restoreCursor(); parseState = .ground
            case 0x44: lineFeed(); parseState = .ground // IND
            case 0x4d: reverseIndex(); parseState = .ground // RI
            case 0x45: cursorColumn = 0; lineFeed(); parseState = .ground // NEL
            case 0x48: tabStops.insert(cursorColumn); parseState = .ground // HTS
            case 0x63: reset(); parseState = .ground // RIS
            case 0x3d: applicationKeypad = true; parseState = .ground
            case 0x3e: applicationKeypad = false; parseState = .ground
            case 0x5c: parseState = .ground
            default: parseState = .ground
            }
        case .charset:
            if charsetTarget == 0x28 { decGraphicsG0 = value == 0x30 }
            if charsetTarget == 0x29 { decGraphicsG1 = value == 0x30 }
            parseState = .ground
        case .hash:
            if value == 0x38 { // DECALN
                let cell = TerminalCell(text: "E", foreground: defaultForeground, background: defaultBackground)
                cells = Array(repeating: Array(repeating: cell, count: columns), count: rows)
                wrappedRows = Array(repeating: false, count: rows)
                cursorColumn = 0; cursorRow = 0; wrapPending = false
            }
            parseState = .ground
        case .dcs:
            if value == 0x1b { parseState = .dcsEscape }
            else if value == 0x9c { parseState = .ground }
        case .dcsEscape:
            parseState = value == 0x5c ? .ground : .dcs
        case .csi:
            if (0x40...0x7e).contains(value) {
                executeCSI(final: Character(UnicodeScalar(value)!), body: csi)
                parseState = .ground
            } else if csi.utf8.count < 256, let scalar = UnicodeScalar(value) { csi.unicodeScalars.append(scalar) }
        case .osc:
            if value == 0x07 || value == 0x9c { finishOSC(); parseState = .ground }
            else if value == 0x1b { parseState = .oscEscape }
            else if osc.utf8.count < 4096, let scalar = UnicodeScalar(value) { osc.unicodeScalars.append(scalar) }
        case .oscEscape:
            if value == 0x5c { finishOSC(); parseState = .ground }
            else { osc.append("\u{1b}"); if let scalar = UnicodeScalar(value) { osc.unicodeScalars.append(scalar) }; parseState = .osc }
        }
    }

    private mutating func put(_ value: UInt32) {
        guard let scalar = UnicodeScalar(value) else { return }
        if appendToPreviousGrapheme(scalar) { return }
        if wrapPending {
            if autoWrap {
                wrappedRows[cursorRow] = true
                cursorColumn = 0; lineFeed()
            }
            wrapPending = false
        }
        let width = max(1, displayWidth(value))
        if width == 2 && cursorColumn == columns - 1 {
            if autoWrap { cursorColumn = 0; lineFeed() } else { return }
        }
        if insertMode { insertCharacters(width) }
        let glyph = decSpecialGlyph(value)
        lastPrinted = glyph
        let cell = TerminalCell(text: glyph, foreground: foreground, background: background,
            bold: bold, faint: faint, italic: italic, underline: underline,
            inverse: inverse, strike: strike, width: width)
        cells[cursorRow][cursorColumn] = cell
        lastGraphemePosition = (cursorRow, cursorColumn)
        if width == 2 { cells[cursorRow][cursorColumn + 1] = TerminalCell(text: "", width: 0) }
        if cursorColumn + width >= columns {
            cursorColumn = columns - 1; wrapPending = autoWrap
        }
        else { cursorColumn += width }
    }

    /// Swift `Character` uses Unicode extended grapheme-cluster boundaries.
    /// Combining marks, Hangul sequences, emoji modifiers, flags, keycaps and
    /// ZWJ emoji therefore follow the same segmentation rules as Swift strings.
    private mutating func appendToPreviousGrapheme(_ scalar: UnicodeScalar) -> Bool {
        guard let position = lastGraphemePosition,
              cells.indices.contains(position.row),
              cells[position.row].indices.contains(position.column),
              cells[position.row][position.column].width != 0 else { return false }
        let oldText = cells[position.row][position.column].text
        let joined = oldText + String(scalar)
        guard joined.count == 1 else { return false }
        cells[position.row][position.column].text = joined
        let oldWidth = cells[position.row][position.column].width
        let newWidth = max(oldWidth, displayWidth(of: joined))
        guard newWidth > oldWidth else { return true }
        let nextColumn = position.column + 1
        guard nextColumn < columns,
              cells[position.row][nextColumn].width == 1,
              cells[position.row][nextColumn].text == " " else { return true }
        let base = cells[position.row][position.column]
        cells[position.row][position.column].width = 2
        cells[position.row][nextColumn] = TerminalCell(text: "", foreground: base.foreground,
            background: base.background, bold: base.bold, faint: base.faint, italic: base.italic,
            underline: base.underline, inverse: base.inverse, strike: base.strike, width: 0)
        if cursorRow == position.row && !wrapPending && cursorColumn == nextColumn {
            if nextColumn + 1 < columns { cursorColumn += 1 }
            else { cursorColumn = columns - 1; wrapPending = autoWrap }
        }
        return true
    }

    private func displayWidth(of grapheme: String) -> Int {
        let widths = grapheme.unicodeScalars.map { max(0, Int(wcwidth(Int32($0.value)))) }
        let hasEmojiJoin = grapheme.unicodeScalars.contains { $0.value == 0x200d || $0.value == 0xfe0f }
        let isFlag = grapheme.unicodeScalars.filter { (0x1f1e6...0x1f1ff).contains($0.value) }.count >= 2
        return min(2, max(hasEmojiJoin || isFlag ? 2 : 1, widths.max() ?? 1))
    }

    private func decSpecialGlyph(_ value: UInt32) -> String {
        guard (useG1 ? decGraphicsG1 : decGraphicsG0), (0x5f...0x7e).contains(value) else { return String(UnicodeScalar(value)!) }
        let map: [UInt32: String] = [0x5f:" ",0x60:"◆",0x61:"▒",0x62:"␉",0x63:"␌",0x64:"␍",0x65:"␊",0x66:"°",0x67:"±",0x68:"␤",0x69:"␋",0x6a:"┘",0x6b:"┐",0x6c:"┌",0x6d:"└",0x6e:"┼",0x71:"─",0x74:"├",0x75:"┤",0x76:"┴",0x77:"┬",0x78:"│",0x7a:"≤",0x7b:"≥",0x7c:"π",0x7d:"≠",0x7e:"£"]
        return map[value] ?? String(UnicodeScalar(value)!)
    }

    private func displayWidth(_ value: UInt32) -> Int {
        let localeWidth = wcwidth(Int32(value))
        if localeWidth >= 0 { return min(2, Int(localeWidth)) }
        if value == 0 || (value >= 0x0300 && value <= 0x036f) || (value >= 0xfe00 && value <= 0xfe0f) { return 0 }
        if (0x1100...0x115f).contains(value) || (0x2e80...0xa4cf).contains(value)
            || (0xac00...0xd7a3).contains(value) || (0xf900...0xfaff).contains(value)
            || (0xfe10...0xfe6f).contains(value) || (0xff00...0xff60).contains(value)
            || (0x1f300...0x1faff).contains(value) || (0x20000...0x3fffd).contains(value) { return 2 }
        return 1
    }

    private mutating func lineFeed() {
        lastGraphemePosition = nil
        wrapPending = false
        if cursorRow == scrollBottom { scrollUp() }
        else { cursorRow = min(rows - 1, cursorRow + 1) }
    }

    private mutating func reverseIndex() {
        if cursorRow == scrollTop {
            cells.insert(blankRow(columns), at: scrollTop); cells.removeLast()
            wrappedRows.insert(false, at: scrollTop); wrappedRows.removeLast()
        } else { cursorRow = max(0, cursorRow - 1) }
    }

    private mutating func scrollUp(_ amount: Int = 1) {
        for _ in 0..<max(0, amount) {
            if scrollTop == 0 && alternate == nil {
                scrollback.append(cells[scrollTop]); scrollbackWrapped.append(wrappedRows[scrollTop])
            }
            cells.remove(at: scrollTop); wrappedRows.remove(at: scrollTop)
            cells.insert(blankRow(columns), at: scrollBottom); wrappedRows.insert(false, at: scrollBottom)
        }
        if scrollback.count > scrollbackLimit {
            let excess = scrollback.count - scrollbackLimit
            scrollback.removeFirst(excess); scrollbackWrapped.removeFirst(excess)
        }
    }

    private mutating func scrollDown(_ amount: Int = 1) {
        for _ in 0..<max(0, amount) {
            cells.remove(at: scrollBottom); wrappedRows.remove(at: scrollBottom)
            cells.insert(blankRow(columns), at: scrollTop); wrappedRows.insert(false, at: scrollTop)
        }
    }

    private mutating func executeCSI(final: Character, body: String) {
        let privateMode = body.hasPrefix("?")
        let clean = privateMode || body.hasPrefix("!") ? String(body.dropFirst()) : body
        let params = clean.split(separator: ";", omittingEmptySubsequences: false).map { Int($0.split(separator: ":", maxSplits: 1).first ?? "") ?? 0 }
        func p(_ index: Int, _ fallback: Int = 1) -> Int { index < params.count && params[index] != 0 ? params[index] : fallback }
        let rowOrigin = originMode ? scrollTop : 0
        switch final {
        case "A": cursorRow = max(rowOrigin, cursorRow - p(0)); wrapPending = false
        case "B", "e": cursorRow = min(originMode ? scrollBottom : rows - 1, cursorRow + p(0)); wrapPending = false
        case "C", "a": cursorColumn = min(columns - 1, cursorColumn + p(0)); wrapPending = false
        case "D": cursorColumn = max(0, cursorColumn - p(0)); wrapPending = false
        case "E": cursorRow = min(rows - 1, cursorRow + p(0)); cursorColumn = 0
        case "F": cursorRow = max(0, cursorRow - p(0)); cursorColumn = 0
        case "G", "`": cursorColumn = min(columns - 1, p(0) - 1)
        case "d": cursorRow = min(rows - 1, rowOrigin + p(0) - 1)
        case "H", "f": cursorRow = min(originMode ? scrollBottom : rows - 1, rowOrigin + p(0) - 1); cursorColumn = min(columns - 1, p(1) - 1)
        case "J": eraseDisplay(params.first ?? 0)
        case "K": eraseLine(params.first ?? 0)
        case "@": insertCharacters(p(0))
        case "P": deleteCharacters(p(0))
        case "X": eraseCharacters(p(0))
        case "L": insertLines(p(0))
        case "M": deleteLines(p(0))
        case "S": scrollUp(p(0))
        case "T": scrollDown(p(0))
        case "m": setGraphics(params)
        case "r":
            scrollTop = max(0, p(0) - 1); scrollBottom = min(rows - 1, p(1, rows) - 1)
            if scrollBottom <= scrollTop { scrollTop = 0; scrollBottom = rows - 1 }
            cursorRow = originMode ? scrollTop : 0; cursorColumn = 0
        case "s": saveCursor()
        case "u": restoreCursor()
        case "g": if params.first == 3 { tabStops.removeAll() } else { tabStops.remove(cursorColumn) }
        case "h", "l": setModes(params, enabled: final == "h", privateMode: privateMode)
        case "n":
            if params.first == 5 { responseBytes += Array("\u{1b}[0n".utf8) }
            else if params.first == 6 { responseBytes += Array("\u{1b}[\(cursorRow + 1);\(cursorColumn + 1)R".utf8) }
        case "c": responseBytes += Array("\u{1b}[?1;2c".utf8)
        case "b":
            for _ in 0..<min(10_000, max(1, params.first ?? 1)) {
                for scalar in lastPrinted.unicodeScalars { put(scalar.value) }
            }
        case "q": if body.hasSuffix(" ") { /* cursor style is retained as a resource in the UI layer */ }
        case "!": reset()
        default: break
        }
        _ = rowOrigin
    }

    private mutating func setModes(_ modes: [Int], enabled: Bool, privateMode: Bool) {
        for mode in modes {
            if privateMode {
                switch mode {
                case 1: applicationCursorKeys = enabled
                case 6: originMode = enabled; cursorRow = enabled ? scrollTop : 0; cursorColumn = 0
                case 7: autoWrap = enabled
                case 25: cursorVisible = enabled
                case 47, 1047, 1049: switchAlternate(enabled)
                case 1048: if enabled { saveCursor() } else { restoreCursor() }
                case 1000, 1002, 1003: mouseTrackingMode = enabled ? mode : 0
                case 1006: mouseSGR = enabled
                case 2004: bracketedPaste = enabled
                default: break
                }
            } else if mode == 4 { insertMode = enabled }
        }
    }

    private mutating func setGraphics(_ params: [Int]) {
        let values = params.isEmpty ? [0] : params
        var i = 0
        while i < values.count {
            let value = values[i]
            switch value {
            case 0: foreground = 7; background = 0; bold = false; faint = false; italic = false; underline = 0; inverse = false; strike = false
            case 1: bold = true
            case 2: faint = true
            case 3: italic = true
            case 4: underline = 1
            case 5, 6: break
            case 7: inverse = true
            case 9: strike = true
            case 21: underline = 2
            case 22: bold = false; faint = false
            case 23: italic = false
            case 24: underline = 0
            case 27: inverse = false
            case 29: strike = false
            case 30...37: foreground = value - 30
            case 39: foreground = 7
            case 40...47: background = value - 40
            case 49: background = 0
            case 90...97: foreground = value - 90 + 8
            case 100...107: background = value - 100 + 8
            case 38, 48:
                if i + 2 < values.count, values[i + 1] == 5 {
                    if value == 38 { foreground = 16 + min(255, max(0, values[i + 2])) }
                    else { background = 16 + min(255, max(0, values[i + 2])) }
                    i += 2
                } else if i + 4 < values.count, values[i + 1] == 2 {
                    let r = min(255, max(0, values[i + 2])), g = min(255, max(0, values[i + 3])), b = min(255, max(0, values[i + 4]))
                    let color = 0x1000000 | (r << 16) | (g << 8) | b
                    if value == 38 { foreground = color } else { background = color }
                    i += 4
                }
            default: break
            }
            i += 1
        }
    }

    private mutating func eraseDisplay(_ mode: Int) {
        if mode == 2 || mode == 3 {
            cells = Array(repeating: blankRow(columns), count: rows)
            wrappedRows = Array(repeating: false, count: rows)
            if mode == 3 { clearScrollback() }
            return
        }
        if mode == 0 {
            eraseLine(0); if cursorRow + 1 < rows { for row in (cursorRow + 1)..<rows { cells[row] = blankRow(columns) } }
        } else if mode == 1 {
            if cursorRow > 0 { for row in 0..<cursorRow { cells[row] = blankRow(columns) } }; eraseLine(1)
        }
    }

    private mutating func eraseLine(_ mode: Int) {
        let range: Range<Int>
        switch mode { case 1: range = 0..<(cursorColumn + 1); case 2: range = 0..<columns; default: range = cursorColumn..<columns }
        for index in range where index < columns { cells[cursorRow][index] = blankCell(defaultForeground, defaultBackground) }
    }

    private mutating func eraseCharacters(_ amount: Int) {
        for column in cursorColumn..<min(columns, cursorColumn + max(1, amount)) { cells[cursorRow][column] = blankCell(defaultForeground, defaultBackground) }
        normalizeWideCells(in: &cells[cursorRow])
    }

    private mutating func insertCharacters(_ amount: Int) {
        let count = min(columns - cursorColumn, max(1, amount))
        cells[cursorRow].insert(contentsOf: Array(repeating: blankCell(defaultForeground, defaultBackground), count: count), at: cursorColumn)
        cells[cursorRow] = Array(cells[cursorRow].prefix(columns))
        normalizeWideCells(in: &cells[cursorRow])
    }

    private mutating func deleteCharacters(_ amount: Int) {
        let count = min(columns - cursorColumn, max(1, amount))
        cells[cursorRow].removeSubrange(cursorColumn..<(cursorColumn + count))
        cells[cursorRow].append(contentsOf: repeatElement(blankCell(defaultForeground, defaultBackground), count: count))
        normalizeWideCells(in: &cells[cursorRow])
    }

    private mutating func insertLines(_ amount: Int) {
        guard (scrollTop...scrollBottom).contains(cursorRow) else { return }
        for _ in 0..<min(max(1, amount), rows) {
            cells.insert(blankRow(columns), at: cursorRow); cells.remove(at: scrollBottom + 1)
            wrappedRows.insert(false, at: cursorRow); wrappedRows.remove(at: scrollBottom + 1)
        }
    }

    private mutating func deleteLines(_ amount: Int) {
        guard (scrollTop...scrollBottom).contains(cursorRow) else { return }
        for _ in 0..<min(max(1, amount), rows) {
            cells.remove(at: cursorRow); cells.insert(blankRow(columns), at: scrollBottom)
            wrappedRows.remove(at: cursorRow); wrappedRows.insert(false, at: scrollBottom)
        }
    }

    private mutating func finishOSC() {
        let parts = osc.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, parts[0] == "0" || parts[0] == "2" { title = String(parts[1]) }
        osc = ""
    }

    private mutating func saveCursor() {
        savedCursor = (cursorColumn, cursorRow)
        savedAttributes = TerminalCell(foreground: foreground, background: background,
            bold: bold, faint: faint, italic: italic, underline: underline, inverse: inverse, strike: strike)
    }

    private mutating func restoreCursor() {
        cursorColumn = min(columns - 1, savedCursor.column); cursorRow = min(rows - 1, savedCursor.row)
        foreground = savedAttributes.foreground; background = savedAttributes.background
        bold = savedAttributes.bold; faint = savedAttributes.faint; italic = savedAttributes.italic
        underline = savedAttributes.underline; inverse = savedAttributes.inverse; strike = savedAttributes.strike
        wrapPending = false
    }

    private mutating func switchAlternate(_ enabled: Bool) {
        if enabled, alternate == nil {
            saveCursor(); alternate = cells; alternateWrappedRows = wrappedRows
            cells = Array(repeating: blankRow(columns), count: rows); wrappedRows = Array(repeating: false, count: rows)
            cursorColumn = 0; cursorRow = 0
        } else if !enabled, let saved = alternate {
            cells = saved; alternate = nil
            if let alternateWrappedRows { wrappedRows = alternateWrappedRows }
            self.alternateWrappedRows = nil
            restoreCursor()
        }
    }

    private mutating func reset() {
        cells = Array(repeating: blankRow(columns), count: rows); cursorColumn = 0; cursorRow = 0
        foreground = 7; background = 0; bold = false; faint = false; italic = false
        underline = 0; inverse = false; strike = false; cursorVisible = true
        applicationCursorKeys = false; applicationKeypad = false; bracketedPaste = false
        mouseTrackingMode = 0; mouseSGR = false; autoWrap = true; originMode = false; insertMode = false
        decGraphicsG0 = false; decGraphicsG1 = false; useG1 = false
        lastGraphemePosition = nil
        scrollTop = 0; scrollBottom = rows - 1; clearScrollback()
        wrappedRows = Array(repeating: false, count: rows); alternate = nil; alternateWrappedRows = nil
        wrapPending = false; responseBytes.removeAll()
    }

    private func blankCell(_ foreground: Int? = nil, _ background: Int? = nil) -> TerminalCell {
        TerminalCell(foreground: foreground ?? defaultForeground, background: background ?? defaultBackground)
    }
    private func blankRow(_ count: Int) -> [TerminalCell] { Array(repeating: blankCell(), count: count) }
}
