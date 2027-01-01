import DtTermWideChar
import Foundation

extension TerminalBuffer {
    /// The numbers of a control sequence; a missing one is 0. Of "4:3" only
    /// the 4 counts. Larger ones than any screen would only overflow.
    private static func read(_ body: ArraySlice<UInt8>, into result: inout [Int]) {
        result.removeAll(keepingCapacity: true)
        var value = 0, isNumber = true, inSubparameter = false
        for byte in body {
            switch byte {
            case 0x3b:
                result.append(isNumber ? value : 0)
                value = 0; isNumber = true; inSubparameter = false
            case 0x3a: inSubparameter = true
            case 0x30...0x39: if !inSubparameter { value = min(65_535, value * 10 + Int(byte - 0x30)) }
            default: if !inSubparameter { isNumber = false }
            }
        }
        result.append(isNumber ? value : 0)
    }

    mutating func executeCSI(final: UInt8) {
        let prefix = csi.first ?? 0
        let privateMode = prefix == UInt8(ascii: "?")
        // "<", "=" and ">" mark sequences of other terminals (xterm's key
        // modes, for one); without the mark they mean something else.
        if (0x3c...0x3e).contains(prefix), final != UInt8(ascii: "c") { return }
        // Such a mark on what is no mode: "ESC [ ? u" asks, it restores nothing.
        if privateMode, !"hlJKnc".utf8.contains(final) { return }
        if prefix == UInt8(ascii: ">") { return responseBytes += Array("\u{1b}[>0;0;0c".utf8) }
        // Out of the buffer while they are used, and back for their memory.
        var params: [Int] = []
        swap(&params, &parameters)
        defer { swap(&params, &parameters) }
        Self.read(csi.dropFirst(privateMode || prefix == UInt8(ascii: "!") ? 1 : 0), into: &params)
        func p(_ index: Int, _ fallback: Int = 1) -> Int { index < params.count && params[index] != 0 ? params[index] : fallback }
        let rowOrigin = originMode ? scrollTop : 0
        switch final {
        case UInt8(ascii: "A"): cursorRow = max(rowOrigin, cursorRow - p(0)); wrapPending = false
        case UInt8(ascii: "B"), UInt8(ascii: "e"): cursorRow = min(originMode ? scrollBottom : rows - 1, cursorRow + p(0)); wrapPending = false
        case UInt8(ascii: "C"), UInt8(ascii: "a"): cursorColumn = min(columns - 1, cursorColumn + p(0)); wrapPending = false
        case UInt8(ascii: "D"): cursorColumn = max(0, cursorColumn - p(0)); wrapPending = false
        case UInt8(ascii: "E"): cursorRow = min(rows - 1, cursorRow + p(0)); cursorColumn = 0; wrapPending = false
        case UInt8(ascii: "F"): cursorRow = max(0, cursorRow - p(0)); cursorColumn = 0; wrapPending = false
        case UInt8(ascii: "G"), UInt8(ascii: "`"): cursorColumn = min(columns - 1, p(0) - 1); wrapPending = false
        case UInt8(ascii: "d"): cursorRow = min(rows - 1, rowOrigin + p(0) - 1); wrapPending = false
        case UInt8(ascii: "H"), UInt8(ascii: "f"): cursorRow = min(originMode ? scrollBottom : rows - 1, rowOrigin + p(0) - 1); cursorColumn = min(columns - 1, p(1) - 1); wrapPending = false
        case UInt8(ascii: "I"):
            let stops = tabStops.filter { $0 > cursorColumn }.sorted()
            cursorColumn = p(0) <= stops.count ? stops[p(0) - 1] : columns - 1; wrapPending = false
        case UInt8(ascii: "Z"):
            let stops = tabStops.filter { $0 < cursorColumn }.sorted(by: >)
            cursorColumn = p(0) <= stops.count ? stops[p(0) - 1] : 0; wrapPending = false
        case UInt8(ascii: "J"): eraseDisplay(params.first ?? 0)
        case UInt8(ascii: "K"): eraseLine(params.first ?? 0)
        case UInt8(ascii: "@"): insertCharacters(p(0))
        case UInt8(ascii: "P"): deleteCharacters(p(0))
        case UInt8(ascii: "X"): eraseCharacters(p(0))
        case UInt8(ascii: "L"): insertLines(p(0))
        case UInt8(ascii: "M"): deleteLines(p(0))
        case UInt8(ascii: "S"): scrollUp(p(0))
        case UInt8(ascii: "T"): scrollDown(p(0))
        case UInt8(ascii: "m"): setGraphics(params)
        case UInt8(ascii: "r"):
            scrollTop = max(0, p(0) - 1); scrollBottom = min(rows - 1, p(1, rows) - 1)
            if scrollBottom <= scrollTop { scrollTop = 0; scrollBottom = rows - 1 }
            cursorRow = originMode ? scrollTop : 0; cursorColumn = 0; wrapPending = false
        case UInt8(ascii: "s"): saveCursor()
        case UInt8(ascii: "u"): restoreCursor()
        case UInt8(ascii: "g"): if params.first == 3 { tabStops.removeAll() } else { tabStops.remove(cursorColumn) }
        case UInt8(ascii: "h"), UInt8(ascii: "l"): setModes(params, enabled: final == UInt8(ascii: "h"), privateMode: privateMode)
        case UInt8(ascii: "n"):
            if params.first == 5 { responseBytes += Array("\u{1b}[0n".utf8) }
            else if params.first == 6 { responseBytes += Array("\u{1b}[\(cursorRow + 1);\(cursorColumn + 1)R".utf8) }
        case UInt8(ascii: "c"): responseBytes += Array("\u{1b}[?1;2c".utf8)
        case UInt8(ascii: "b"):
            for _ in 0..<min(10_000, max(1, params.first ?? 1)) {
                put(lastPrinted)
            }
        default: break
        }
    }

    private mutating func setModes(_ modes: [Int], enabled: Bool, privateMode: Bool) {
        for mode in modes {
            if privateMode {
                switch mode {
                case 1: applicationCursorKeys = enabled
                case 6: originMode = enabled; cursorRow = enabled ? scrollTop : 0; cursorColumn = 0; wrapPending = false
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

    private mutating func setGraphics(_ values: [Int]) {
        var i = 0
        while i < values.count {
            let value = values[i]
            switch value {
            case 0: resetPen()
            case 1: pen.attributes.insert(.bold)
            case 2: pen.attributes.insert(.faint)
            case 3: pen.attributes.insert(.italic)
            case 4: pen.underline = 1
            case 5, 6: break
            case 7: pen.attributes.insert(.inverse)
            case 9: pen.attributes.insert(.strike)
            case 21: pen.underline = 2
            case 22: pen.attributes.remove(.bold); pen.attributes.remove(.faint)
            case 23: pen.attributes.remove(.italic)
            case 24: pen.underline = 0
            case 27: pen.attributes.remove(.inverse)
            case 29: pen.attributes.remove(.strike)
            case 30...37: pen.foreground = UInt32(value - 30)
            case 39: pen.foreground = blank.foreground
            case 40...47: pen.background = UInt32(value - 40)
            case 49: pen.background = blank.background
            case 90...97: pen.foreground = UInt32(value - 90 + 8)
            case 100...107: pen.background = UInt32(value - 100 + 8)
            case 38, 48:
                if i + 2 < values.count, values[i + 1] == 5 {
                    if value == 38 { pen.foreground = UInt32(16 + min(255, max(0, values[i + 2]))) }
                    else { pen.background = UInt32(16 + min(255, max(0, values[i + 2]))) }
                    i += 2
                } else if i + 4 < values.count, values[i + 1] == 2 {
                    let r = min(255, max(0, values[i + 2])), g = min(255, max(0, values[i + 3])), b = min(255, max(0, values[i + 4]))
                    let color = 0x1000000 | (r << 16) | (g << 8) | b
                    if value == 38 { pen.foreground = UInt32(color) } else { pen.background = UInt32(color) }
                    i += 4
                }
            default: break
            }
            i += 1
        }
    }

    mutating func finishOSC() {
        let parts = osc.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, parts[0] == "0" || parts[0] == "2" { title = String(parts[1]) }
        osc = ""
    }
}
