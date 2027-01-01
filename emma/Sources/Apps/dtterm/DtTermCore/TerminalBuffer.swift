import DtTermWideChar
import Foundation

/// Stateful VT-style screen model. It accepts both complete Swift strings and
/// byte chunks, retaining partial UTF-8 sequences between PTY reads.
public struct TerminalBuffer: Sendable {
    public internal(set) var columns: Int
    public internal(set) var rows: Int
    var cells: [[TerminalCell]]
    public internal(set) var cursorColumn = 0
    public internal(set) var cursorRow = 0
    public internal(set) var title = "Terminal"
    public internal(set) var cursorVisible = true
    public internal(set) var applicationCursorKeys = false
    public internal(set) var applicationKeypad = false
    public internal(set) var bracketedPaste = false
    public internal(set) var mouseTrackingMode = 0
    public internal(set) var mouseSGR = false
    public internal(set) var autoWrap = true
    public internal(set) var originMode = false
    public internal(set) var insertMode = false
    public internal(set) var responseBytes: [UInt8] = []
    public internal(set) var bellCount = 0

    enum ParseState: Sendable { case ground, escape, csi, osc, oscEscape, charset, hash, dcs, dcsEscape }
    var parseState: ParseState = .ground
    var csi: [UInt8] = []
    /// The numbers of the last control sequence; kept for their memory.
    var parameters: [Int] = []
    var osc = ""
    var charsetTarget: UInt32 = 0
    var decGraphicsG0 = false
    var decGraphicsG1 = false
    var useG1 = false
    var scrollTop = 0
    var scrollBottom: Int
    var wrappedRows: [Bool]
    var scrollback: Scrollback
    var clusters = ClusterTable()
    var savedCursor = (column: 0, row: 0)
    var savedPen: TerminalCell
    /// An empty cell in the default colours.
    let blank: TerminalCell
    /// What erasing leaves: the background is that of the text to come.
    var erased: TerminalCell {
        var cell = blank
        cell.background = pen.background
        return cell
    }
    /// A space with the colours and attributes of the text to come.
    var pen: TerminalCell
    var wrapPending = false
    var lastGraphemePosition: (row: Int, column: Int)?
    var tabStops: Set<Int>
    var alternate: [[TerminalCell]]?
    var alternateWrappedRows: [Bool]?
    var utf8Pending: [UInt8] = []
    var lastPrinted: UInt32 = 0x20

    public init(columns: Int = 80, rows: Int = 24, defaultForeground: Int = 7,
                defaultBackground: Int = 0, scrollbackLimit: Int = 10_000,
                applicationCursorKeys: Bool = false, applicationKeypad: Bool = false,
                autoWrap: Bool = true) {
        let safeColumns = max(2, columns), safeRows = max(2, rows)
        self.columns = safeColumns; self.rows = safeRows
        scrollback = Scrollback(limit: scrollbackLimit)
        blank = TerminalCell(foreground: UInt32(clamping: defaultForeground), background: UInt32(clamping: defaultBackground))
        pen = blank; savedPen = blank
        self.applicationCursorKeys = applicationCursorKeys
        self.applicationKeypad = applicationKeypad
        self.autoWrap = autoWrap
        scrollBottom = safeRows - 1
        cells = Array(repeating: Array(repeating: blank, count: safeColumns), count: safeRows)
        wrappedRows = Array(repeating: false, count: safeRows)
        tabStops = Set(stride(from: 8, to: safeColumns, by: 8))
    }

    public mutating func takeResponses() -> [UInt8] {
        defer { responseBytes.removeAll(keepingCapacity: true) }
        return responseBytes
    }

    public var historyRows: Int { scrollback.count }
    /// The saved lines that are gone; with `historyRows` it only grows, so
    /// it tells how far the text has moved.
    public var droppedRows: Int { scrollback.dropped }
    /// A full-screen program such as vi has the screen.
    public var isAlternateScreen: Bool { alternate != nil }
    public var defaultBackground: UInt32 { blank.background }
    public var maximumScrollbackOffset: Int { scrollback.count }

}
