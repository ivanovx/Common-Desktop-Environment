import DtTermWideChar
import Foundation

extension TerminalBuffer {
    public mutating func feed(_ text: String) {
        for scalar in text.unicodeScalars { consume(scalar.value) }
    }

    public mutating func feed(bytes: [UInt8]) {
        if utf8Pending.isEmpty {
            decode(bytes)
        } else {
            let joined = utf8Pending + bytes
            utf8Pending.removeAll(keepingCapacity: true)
            decode(joined)
        }
    }

    private mutating func decode(_ bytes: [UInt8]) {
        bytes.withUnsafeBufferPointer { bytes in
            var index = 0
            while index < bytes.count {
                let first = bytes[index]
                if first < 0x80 {
                    var end = index
                    if parseState == .ground, !insertMode, !(useG1 ? decGraphicsG1 : decGraphicsG0) {
                        while end < bytes.count, bytes[end] >= 0x20, bytes[end] < 0x7f { end += 1 }
                    }
                    if end > index {
                        putASCII(UnsafeBufferPointer(rebasing: bytes[index..<end]))
                        index = end
                    } else {
                        consume(UInt32(first))
                        index += 1
                    }
                    continue
                }
                let length: Int
                switch first {
                case 0xC2...0xDF: length = 2
                case 0xE0...0xEF: length = 3
                case 0xF0...0xF4: length = 4
                default: consume(0xFFFD); index += 1; continue
                }
                guard bytes.count - index >= length else {
                    utf8Pending.append(contentsOf: bytes[index...])
                    return
                }
                consume(Self.scalar(UnsafeBufferPointer(rebasing: bytes[index..<(index + length)])))
                index += length
            }
        }
    }

    /// The scalar of a sequence of 2 to 4 bytes, or U+FFFD when it is not valid.
    static func scalar(_ bytes: UnsafeBufferPointer<UInt8>) -> UInt32 {
        var value = UInt32(bytes[0]) & (0x7f >> UInt32(bytes.count))
        for byte in bytes.dropFirst() {
            guard byte & 0xC0 == 0x80 else { return 0xFFFD }
            value = value << 6 | UInt32(byte & 0x3F)
        }
        let smallest: UInt32 = bytes.count == 2 ? 0x80 : bytes.count == 3 ? 0x800 : 0x10000
        return value >= smallest && UnicodeScalar(value) != nil ? value : 0xFFFD
    }

    /// Printable ASCII, the bulk of all output: fills a row at a time.
    private mutating func putASCII(_ bytes: UnsafeBufferPointer<UInt8>) {
        var index = 0
        while index < bytes.count {
            // Wraps the line, and joins the character to the one before if it must.
            put(UInt32(bytes[index]))
            index += 1
            guard !wrapPending else { continue }
            let count = min(bytes.count - index, columns - cursorColumn)
            guard count > 0 else { continue }
            var cell = pen
            let start = cursorColumn
            cells[cursorRow].withUnsafeMutableBufferPointer { row in
                for offset in 0..<count {
                    cell.glyph = UInt32(bytes[index + offset])
                    row[start + offset] = cell
                }
            }
            index += count
            lastPrinted = cell.glyph
            lastGraphemePosition = (cursorRow, start + count - 1)
            if start + count >= columns { cursorColumn = columns - 1; wrapPending = autoWrap }
            else { cursorColumn = start + count }
        }
    }

    /// The next tab stop of the row, or its last column.
    private func nextTabStop() -> Int {
        var column = cursorColumn + 1
        while column < columns - 1, !tabStops.contains(column) { column += 1 }
        return min(columns - 1, column)
    }

    private mutating func consume(_ value: UInt32) {
        switch parseState {
        case .ground:
            if value == 0x1b { lastGraphemePosition = nil; parseState = .escape }
            else if value == 0x9b { lastGraphemePosition = nil; csi.removeAll(keepingCapacity: true); parseState = .csi }
            else if value == 0x9d { lastGraphemePosition = nil; osc = ""; parseState = .osc }
            else if value == 0x0d { lastGraphemePosition = nil; cursorColumn = 0; wrapPending = false }
            else if value == 0x0a || value == 0x0b || value == 0x0c { lastGraphemePosition = nil; lineFeed() }
            else if value == 0x08 { lastGraphemePosition = nil; cursorColumn = max(0, cursorColumn - 1); wrapPending = false }
            else if value == 0x09 { lastGraphemePosition = nil; cursorColumn = nextTabStop(); wrapPending = false }
            else if value == 0x07 { bellCount &+= 1 }
            else if value == 0x0e { lastGraphemePosition = nil; useG1 = true }
            else if value == 0x0f { lastGraphemePosition = nil; useG1 = false }
            else if value >= 0x20 && value != 0x7f { put(value) }
            else { lastGraphemePosition = nil }
        case .escape:
            switch value {
            case 0x5b: csi.removeAll(keepingCapacity: true); parseState = .csi
            case 0x5d: osc = ""; parseState = .osc
            case 0x50: parseState = .dcs // Ignore DCS payloads through ST.
            case 0x23: parseState = .hash
            case 0x20: charsetTarget = value; parseState = .charset // ESC SP F: one more to skip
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
                var cell = blank
                cell.glyph = 0x45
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
            if value == 0x1b { // A new sequence ends one that was cut short.
                parseState = .escape
            } else if (0x40...0x7e).contains(value) {
                executeCSI(final: UInt8(value))
                parseState = .ground
            } else if csi.count < 256 { csi.append(UInt8(truncatingIfNeeded: min(value, 0x7f))) }
        case .osc:
            if value == 0x07 || value == 0x9c { finishOSC(); parseState = .ground }
            else if value == 0x1b { parseState = .oscEscape }
            else if osc.utf8.count < 4096, let scalar = UnicodeScalar(value) { osc.unicodeScalars.append(scalar) }
        case .oscEscape:
            if value == 0x5c { finishOSC(); parseState = .ground }
            else { osc.append("\u{1b}"); if let scalar = UnicodeScalar(value) { osc.unicodeScalars.append(scalar) }; parseState = .osc }
        }
    }

    mutating func put(_ value: UInt32) {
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
        lastPrinted = decSpecialGlyph(value)
        var cell = pen
        cell.glyph = lastPrinted
        cell.width = UInt8(width)
        cells[cursorRow][cursorColumn] = cell
        lastGraphemePosition = (cursorRow, cursorColumn)
        if width == 2 { cells[cursorRow][cursorColumn + 1] = .continuation(of: cell) }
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
        let old = cells[position.row][position.column]
        if TerminalCell.standsAlone(scalar.value), TerminalCell.standsAlone(old.glyph) { return false }
        let joined = clusters.text(old.glyph) + String(scalar)
        guard joined.count == 1 else { return false }
        guard let glyph = clusters.glyph(for: joined) else { return true }
        cells[position.row][position.column].glyph = glyph
        let oldWidth = Int(old.width)
        let newWidth = max(oldWidth, displayWidth(of: joined))
        guard newWidth > oldWidth else { return true }
        let nextColumn = position.column + 1
        guard nextColumn < columns,
              cells[position.row][nextColumn].width == 1,
              cells[position.row][nextColumn].glyph == 0x20 else { return true }
        cells[position.row][position.column].width = 2
        cells[position.row][nextColumn] = .continuation(of: cells[position.row][position.column])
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

    private static let decGraphics = Array(" ◆▒␉␌␍␊°±␤␋┘┐┌└┼⎺⎻─⎼⎽├┤┴┬│≤≥π≠£·".unicodeScalars).map(\.value)

    private func decSpecialGlyph(_ value: UInt32) -> UInt32 {
        guard useG1 ? decGraphicsG1 : decGraphicsG0, (0x5f...0x7e).contains(value) else { return value }
        return Self.decGraphics[Int(value - 0x5f)]
    }

    private func displayWidth(_ value: UInt32) -> Int {
        switch value {
        // ASCII, Latin (without the soft hyphen), Cyrillic: one column each,
        // without asking the C library for every letter.
        case 0x20..<0x7f, 0xa1..<0xad, 0xae..<0x300, 0x400..<0x483, 0x48a..<0x530: return 1
        default: break
        }
        let localeWidth = wcwidth(Int32(value))
        if localeWidth >= 0 { return min(2, Int(localeWidth)) }
        if value == 0 || (value >= 0x0300 && value <= 0x036f) || (value >= 0xfe00 && value <= 0xfe0f) { return 0 }
        if (0x1100...0x115f).contains(value) || (0x2e80...0xa4cf).contains(value)
            || (0xac00...0xd7a3).contains(value) || (0xf900...0xfaff).contains(value)
            || (0xfe10...0xfe6f).contains(value) || (0xff00...0xff60).contains(value)
            || (0x1f300...0x1faff).contains(value) || (0x20000...0x3fffd).contains(value) { return 2 }
        return 1
    }
}
