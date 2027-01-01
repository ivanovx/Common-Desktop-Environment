import EDSWork
import DtTermCore
import DtTermSystem
import Foundation
import Glibc
import MotifX11

/// One terminal: the shell, its screen and the window that shows it.
///
/// Everything runs on the X thread, in `run`.
final class TerminalApp {
    typealias Position = (column: Int, row: Int)

    enum StartError: Error, CustomStringConvertible {
        case noVisual
        case renderer(Error)
        case pseudoTerminal(Error)

        var description: String {
            switch self {
            case .noVisual: return "cannot get the X visual"
            case .renderer(let error): return "cannot create Pango renderer: \(error)"
            case .pseudoTerminal(let error): return "cannot create pseudo-terminal: \(error)"
            }
        }
    }

    let display: OpaquePointer
    let settings: TerminalSettings
    let window: TerminalWindow
    let renderer: PangoRenderer
    let inputMethod: XIMController
    let process: PTYProcess
    let selection: X11Selection
    let scheduler = TimerScheduler()
    private let childSignals = SignalWatcher([SIGCHLD])
    var terminal: TerminalBuffer
    var isRunning = true

    // What the window shows.
    var width: Int, height: Int
    var scrollbackOffset = 0
    var showsScrollbar: Bool
    var activeMenu: TerminalPopup?
    var dialog: TerminalDialog?
    var fontName: String
    /// Something in the rows of text changed; only such rows are painted.
    var textChanged = false
    /// Everything has to be painted: the size, the font, a menu or a dialog.
    var isDirty = true
    /// Output can change the screen thousands of times a second; it is
    /// shown at most this often (nanoseconds).
    private static let frameInterval: UInt64 = 16_000_000
    /// On a slow machine a whole screen takes long. While output streams in,
    /// painting gets at most a quarter of the time, but a tenth of a second
    /// is the longest that anyone waits.
    private static let longestFrameInterval: UInt64 = 100_000_000
    private var nextFrame: UInt64 = 0

    // The mouse.
    var selected: (start: Position, end: Position)?
    var isSelecting = false
    /// Where the button went down; the selection starts when the pointer
    /// leaves this character.
    var selectionStart: Position = (0, 0)
    /// The text of `selected`, as it was then.
    var selectedText = ""
    var isDraggingScrollbar = false
    var lastClick: (time: Date, position: Position, count: Int)?

    // The cursor and the bell.
    var blinksCursor: Bool
    private var isCursorPhaseOn = true
    var hasFocus = false
    /// The cursor stops blinking (and dtterm stops waking up) 10 s after
    /// the last key press, click or output.
    private var lastActivity = Date()
    private var isBlinking: Bool { blinksCursor && hasFocus && overlay == nil && Date().timeIntervalSince(lastActivity) < 10 }
    private var seenBells: Int
    private var isBellShown = false

    init(display: OpaquePointer, settings: TerminalSettings) throws {
        self.display = display
        self.settings = settings
        DisplayScale.configure(display)
        width = settings.columns * 10 + 18
        height = settings.rows * 18 + 26
        guard let window = TerminalWindow(display: display, title: settings.title, width: width, height: height) else {
            throw StartError.noVisual
        }
        self.window = window
        do {
            renderer = try PangoRenderer(display: display, window: window.window, visual: window.visual,
                                         colormap: window.colormap, fontName: settings.fontName,
                                         width: width, height: height, menuBarVisible: settings.showsMenuBar)
        } catch { throw StartError.renderer(error) }
        let sideWidth = settings.showsScrollbar ? renderer.scrollbarWidth : 0
        width = settings.columns * renderer.cellWidth + sideWidth
        height = settings.rows * renderer.cellHeight + renderer.menuHeight
        renderer.resize(width: width, height: height)
        window.show(width: width, height: height, cellWidth: renderer.cellWidth, cellHeight: renderer.cellHeight,
                    menuHeight: renderer.menuHeight, sideWidth: sideWidth)
        inputMethod = XIMController(display: display, window: window.window)
        if !inputMethod.isAvailable { fputs("dtterm: XIM unavailable; using XLookupString fallback\n", stderr) }

        terminal = TerminalBuffer(columns: settings.columns, rows: settings.rows,
                                  defaultForeground: settings.foreground, defaultBackground: settings.background,
                                  scrollbackLimit: settings.scrollbackLimit,
                                  applicationCursorKeys: settings.applicationCursorKeys,
                                  applicationKeypad: settings.applicationKeypad, autoWrap: settings.autoWrap)
        do {
            process = try PTYProcess(command: settings.command, columns: settings.columns, rows: settings.rows,
                                     loginShell: settings.isLoginShell, terminalName: settings.terminalName)
        } catch { throw StartError.pseudoTerminal(error) }
        selection = X11Selection(display: display, window: window.window)
        fontName = settings.fontName
        showsScrollbar = settings.showsScrollbar
        blinksCursor = settings.blinksCursor
        seenBells = terminal.bellCount
    }

    // MARK: The loop

    func run() {
        let shell = X11EventLoop.Source(fileDescriptor: process.master, wantsOutput: { [process] in process.hasPendingInput }) {
            [unowned self] in
            process.flushPendingInput()
            readOutput()
            // At its end the descriptor is ready for ever; SIGCHLD tells the rest.
            return !process.isAtEnd
        }
        let ends = X11EventLoop.Source(fileDescriptor: childSignals.fileDescriptor) { [unowned self] in
            while childSignals.next() != nil {}
            process.checkForEnd()
            // The last words of the shell can still be there.
            readOutput()
            return true
        }
        let loop = X11EventLoop(display: display, sources: [shell, ends], scheduler: scheduler,
                                mailbox: MainThreadMailbox()) { [unowned self] in handle(&$0) }
        loop.run(while: { isRunning }, onBatchEnd: showChanges)
        process.terminate()
    }

    /// Paints what changed, now or when the next frame is due.
    private func showChanges() {
        updateBlinking()
        guard isDirty || textChanged else { return }
        let now = MonotonicClock.now()
        guard now < nextFrame else { return render() }
        scheduler.scheduleIfIdle("frame", after: Double(nextFrame - now) / 1_000_000_000) {}
    }

    private func readOutput() {
        defer { if process.hasEnded, !process.hasMoreOutput { isRunning = false } }
        showOutput()
    }

    private func showOutput() {
        let output = process.readAvailable()
        guard !output.isEmpty else { return }
        showCursor()
        let title = terminal.title
        let dropped = terminal.droppedRows, history = terminal.historyRows
        terminal.feed(bytes: output)
        textMoved(dropped: terminal.droppedRows - dropped, history: terminal.historyRows - history)
        if terminal.bellCount != seenBells {
            seenBells = terminal.bellCount
            if settings.hasVisualBell { showBell() } else { _ = XBell(display, 0) }
        }
        let replies = terminal.takeResponses()
        if !replies.isEmpty { process.write(replies) }
        textChanged = true
        if terminal.title != title { window.setTitle(terminal.title) }
    }

    /// The cursor is there at once after a key or output, not in its dark phase.
    func showCursor() {
        lastActivity = Date()
        scheduler.cancel("blink")
        guard !isCursorPhaseOn else { return }
        isCursorPhaseOn = true
        textChanged = true
    }

    /// An idle terminal has no timer and does not wake up.
    private func updateBlinking() {
        if isBlinking {
            scheduler.scheduleIfIdle("blink", after: settings.blinkInterval) { [unowned self] in
                isCursorPhaseOn.toggle()
                textChanged = true
            }
        } else {
            scheduler.cancel("blink")
            guard !isCursorPhaseOn else { return }
            isCursorPhaseOn = true
            textChanged = true
        }
    }

    private func showBell() {
        isBellShown = true
        isDirty = true
        scheduler.schedule("bell", after: 0.12) { [unowned self] in
            isBellShown = false
            isDirty = true
        }
    }

    // MARK: The screen

    private func render() {
        let start = MonotonicClock.now()
        if isDirty { renderer.invalidate() }
        renderer.draw(terminal, width: width, height: height, scrollbackOffset: scrollbackOffset,
                      selectedRange: selected.map { ($0.start, $0.end) },
                      hasFocus: hasFocus,
                      cursorVisible: !blinksCursor || isCursorPhaseOn, scrollbarDragging: isDraggingScrollbar,
                      showScrollbar: showsScrollbar, overlay: overlay)
        if isBellShown {
            // Brief invert flash without blocking the event loop.
            window.invert(width: width, height: height)
            renderer.invalidate()
        }
        textChanged = false
        isDirty = false
        let end = MonotonicClock.now()
        nextFrame = end + min(Self.longestFrameInterval, max(Self.frameInterval, (end - start) * 3))
    }

    func scroll(by lines: Int) {
        scrollbackOffset = max(0, min(terminal.maximumScrollbackOffset, scrollbackOffset + lines))
        textChanged = true
    }

    /// Fits the rows and columns to the window.
    func updateGrid() {
        let contentWidth = max(1, width - (showsScrollbar ? renderer.scrollbarWidth : 0))
        let columns = max(2, contentWidth / renderer.cellWidth)
        let rows = max(2, (height - renderer.menuHeight) / renderer.cellHeight)
        window.setSizeSteps(cellWidth: renderer.cellWidth, cellHeight: renderer.cellHeight, menuHeight: renderer.menuHeight,
                            sideWidth: showsScrollbar ? renderer.scrollbarWidth : 0)
        isDirty = true
        guard columns != terminal.columns || rows != terminal.rows else { return }
        terminal.resize(columns: columns, rows: rows)
        // The rows have other numbers now.
        clearSelection()
        scrollbackOffset = min(scrollbackOffset, terminal.maximumScrollbackOffset)
        process.resize(columns: columns, rows: rows)
    }

    /// While the window is being dragged the text is broken anew ten times a
    /// second at most: the shell draws its line again each time.
    func sizeChanged(width: Int, height: Int) {
        guard width != self.width || height != self.height else { return }
        self.width = width
        self.height = height
        renderer.resize(width: width, height: height)
        isDirty = true
        scheduler.scheduleIfIdle("grid", after: 0.1) { [unowned self] in updateGrid() }
    }

    func setFont(_ name: String) {
        fontName = name
        renderer.setFont(name)
        updateGrid()
    }
}
