import CX11
import MotifX11
import DtPadCore
import Foundation
import MotifGraphics

enum KS {
    static let backSpace: UInt = 0xff08, tab: UInt = 0xff09, returnKey: UInt = 0xff0d, kpEnter: UInt = 0xff8d
    static let escape: UInt = 0xff1b, home: UInt = 0xff50, left: UInt = 0xff51, up: UInt = 0xff52
    static let right: UInt = 0xff53, down: UInt = 0xff54, pageUp: UInt = 0xff55, pageDown: UInt = 0xff56
    static let end: UInt = 0xff57, insert: UInt = 0xff63, delete: UInt = 0xffff, f3: UInt = 0xffc0
}

struct MenuItem { var id: String; var label: String; var shortcut = ""; var separator = false }

let menus: [(title: String, items: [MenuItem])] = [
    ("File", [MenuItem(id: "new", label: "New", shortcut: "Ctrl+N"), MenuItem(id: "open", label: "Open...", shortcut: "Ctrl+O"),
              MenuItem(id: "include", label: "Include..."), MenuItem(id: "save", label: "Save", shortcut: "Ctrl+S"),
              MenuItem(id: "saveas", label: "Save As..."), MenuItem(id: "print", label: "Print"),
              MenuItem(id: "exit", label: "Exit", shortcut: "Ctrl+Q", separator: true)]),
    ("Edit", [MenuItem(id: "undo", label: "Undo", shortcut: "Ctrl+Z"), MenuItem(id: "redo", label: "Redo", shortcut: "Ctrl+Y"),
              MenuItem(id: "cut", label: "Cut", shortcut: "Ctrl+X", separator: true), MenuItem(id: "copy", label: "Copy", shortcut: "Ctrl+C"),
              MenuItem(id: "paste", label: "Paste", shortcut: "Ctrl+V"), MenuItem(id: "clear", label: "Clear"),
              MenuItem(id: "delete", label: "Delete"), MenuItem(id: "selectall", label: "Select All", shortcut: "Ctrl+A"),
              MenuItem(id: "find", label: "Find...", shortcut: "Ctrl+F", separator: true), MenuItem(id: "findnext", label: "Find Next", shortcut: "F3"),
              MenuItem(id: "change", label: "Change...", shortcut: "Ctrl+H"), MenuItem(id: "changeall", label: "Change All...")]),
    ("Format", [MenuItem(id: "settings", label: "Settings..."), MenuItem(id: "paragraph", label: "Paragraph"),
                MenuItem(id: "formatall", label: "All")]),
    ("Options", [MenuItem(id: "wrap", label: "Wrap To Fit"), MenuItem(id: "overstrike", label: "Overstrike", shortcut: "Insert"),
                 MenuItem(id: "statusline", label: "Status Line")]),
]

enum Mode {
    case edit
    case input(label: String, text: [Character], cursor: Int, onEnter: (String) -> Void)
    case confirm(label: String, keys: String, handler: (Character) -> Void)
}

var panicSessionForSignals: PadSession?

final class PadView {
    let session: PadSession
    let canvas: XCanvas
    var doc: TextDocument { session.doc }

    var width = 0, height = 0
    let menuH = 22, barH = 20, sbW = 12, pad = 4, menuRowH = 20
    var charW = 7, lineH = 14
    var topLine = 0, leftCol = 0
    var desiredCol = 0
    var layoutCache: (version: Int, columns: Int?, layout: LineLayout)?
    var mode = Mode.edit
    var message: (text: String, error: Bool)?
    var openMenu: Int?
    var hoverItem: Int?
    var dragging = false
    var lastClick: (pos: Int, time: Date)?
    var running = true
    private let scheduler = TimerScheduler()
    var needsRedraw = true
    /// What the window shows.
    var scene = PaintedScene<PadLook>()
    var caretOn = true
    var lastBlink = Date()
    /// The caret stops blinking (and the editor stops waking up) this long
    /// after the last key press.
    var lastTyping = Date()
    private var isBlinking: Bool { Date().timeIntervalSince(lastTyping) < 10 }
    var wmDelete: Atom = 0
    var formatSettings = FormatSettings()
    var lastFind = ""
    var lastChange = ""
    var menuRects: [Rect] = []
    var itemRects: [(Rect, MenuItem)] = []

    let chrome = RGB(0xAEB2C3), paper = RGB(0xFFFFFF), selBG = RGB(0x4A5A8A)

    init?(session: PadSession) {
        self.session = session
        guard let d = XOpenDisplay(nil),
              let c = XCanvas(display: d, fonts: ["-misc-fixed-medium-r-normal--13-*-*-*-c-*-iso8859-1", "fixed", "6x13"])
        else { FileHandle.standardError.write(Data("dtpad: cannot open X display\n".utf8)); return nil }
        canvas = c
        charW = c.charWidth
        lineH = c.fontHeight + 1
        width = 80 * charW + 2 * pad + sbW
        height = menuH + 24 * lineH + barH
    }

    // MARK: - Цикъл

    func run(exitAfter: Double? = nil) {
        let mask = XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask | XConst.exposureMask
            | XConst.structureNotifyMask | XConst.keyPressMask
        let win = canvas.makeWindow(x: 120, y: 120, width: width, height: height, overrideRedirect: false, eventMask: mask)
        canvas.attach(window: win, width: width, height: height)
        wmDelete = canvas.atom("WM_DELETE_WINDOW")
        XSetWMProtocols(canvas.display, win, &wmDelete, 1)
        var hint = XClassHint(res_name: strdup("dtpad"), res_class: strdup("Dtpad"))
        XSetClassHint(canvas.display, win, &hint)
        XMapRaised(canvas.display, win)
        session.wrapColumns = textColumns
        syncTitle()
        showSessionMessages()

        if let exitAfter { scheduler.schedule("exit", after: exitAfter) { [unowned self] in running = false } }
        X11EventLoop(display: canvas.display, scheduler: scheduler, mailbox: MainThreadMailbox()) { [unowned self] event in
            handle(&event)
        }
        .run(while: { running }, onBatchEnd: {
            blinkCaret()
            if needsRedraw { redraw() }
        })
    }

    /// Turns the caret on or off when it is time, and sleeps until the next time.
    private func blinkCaret() {
        guard isBlinking else {
            if !caretOn { caretOn = true; needsRedraw = true }
            return
        }
        if Date().timeIntervalSince(lastBlink) >= 0.5 { lastBlink = Date(); caretOn.toggle(); needsRedraw = true }
        scheduler.scheduleIfIdle("caret", after: 0.5 - Date().timeIntervalSince(lastBlink)) {}
    }

    func syncTitle() { XStoreName(canvas.display, canvas.window, session.title) }

    // MARK: - Геометрия

    var textRect: Rect { Rect(x: 0, y: menuH, width: width - sbW, height: max(lineH, height - menuH - barH)) }
    var textColumns: Int { max(8, (textRect.width - 2 * pad) / charW) }
    var rows: Int { max(1, textRect.height / lineH) }

    var layout: LineLayout {
        let cols: Int? = session.options.wrapToFit ? textColumns : nil
        if let c = layoutCache, c.version == doc.version, c.columns == cols { return c.layout }
        let l = LineLayout(doc, columns: cols)
        layoutCache = (doc.version, cols, l)
        return l
    }

    /// Показвана колона (с табове до 8) на офсет в рамките на реда.
    func displayColumn(_ lineStart: Int, _ pos: Int) -> Int {
        var col = 0
        var i = lineStart
        while i < pos && i < doc.count {
            col += doc.scalars[i] == "\t" ? 8 - col % 8 : 1
            i += 1
        }
        return col
    }

    /// Офсетът, чиято граница е най-близо до показваната колона `target` (x е вече закръглен).
    private func offsetFor(column target: Int, in line: VisualLine) -> Int {
        var col = 0, i = line.start
        let limit = line.soft && line.end > line.start ? line.end - 1 : line.end
        while i < limit {
            if col >= target { return i }
            col += doc.scalars[i] == "\t" ? 8 - col % 8 : 1
            i += 1
        }
        return limit
    }

    func position(atX x: Int, y: Int) -> Int {
        let l = layout
        let row = max(0, min(l.lines.count - 1, (y - textRect.y) / lineH + topLine))
        let col = max(0, (x - pad + charW / 2) / charW + leftCol)
        return offsetFor(column: col, in: l.lines[row])
    }

    func ensureCursorVisible() {
        let l = layout
        let i = l.index(of: doc.cursor)
        if i < topLine { topLine = i }
        if i >= topLine + rows { topLine = i - rows + 1 }
        topLine = max(0, min(topLine, max(0, l.lines.count - rows)))
        if !session.options.wrapToFit {
            let col = displayColumn(l.lines[i].start, doc.cursor)
            let vis = textColumns
            if col < leftCol { leftCol = col }
            if col >= leftCol + vis - 1 { leftCol = col - vis + 2 }
        } else { leftCol = 0 }
        needsRedraw = true
    }

}

/// X IO грешка (сървърът изчезна) -> PanicSave.
func XSetIOErrorHandlerHook() {
    XSetIOErrorHandler { _ in
        panicSessionForSignals?.panicSave()
        _exit(1)
    }
}
