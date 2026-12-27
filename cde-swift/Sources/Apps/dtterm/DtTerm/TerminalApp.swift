import DtTermCore
import DtTermSystem
import Foundation
import Glibc
import MotifX11

/// One terminal: the shell, its screen and the window that shows it.
///
/// Everything runs on the X thread; `run` sleeps until one of them has
/// something to say.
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
    var terminal: TerminalBuffer
    var isRunning = true

    // What the window shows.
    var width: Int, height: Int
    var scrollbackOffset = 0
    var showsScrollbar: Bool
    var activeMenu: TerminalMenu?
    var dialog: TerminalDialog?
    var fontName: String
    /// Something in the rows of text changed; only such rows are painted.
    var textChanged = false
    /// Everything has to be painted: the size, the font, a menu or a dialog.
    var isDirty = true
    /// Output can change the screen thousands of times a second; it is
    /// shown at most this often (nanoseconds).
    private static let frameInterval: UInt64 = 16_000_000
    private var nextFrame: UInt64 = 0

    // The mouse.
    var selected: (start: Position, end: Position)?
    var isSelecting = false
    var isDraggingScrollbar = false
    var lastClick: (time: Date, position: Position, count: Int)?

    // The cursor and the bell.
    var blinksCursor: Bool
    private var isCursorPhaseOn = true
    private var nextBlink: Date
    /// The cursor stops blinking (and dtterm stops waking up) 10 s after
    /// the last key press, click or output.
    var lastActivity = Date()
    private var isBlinking: Bool { blinksCursor && Date().timeIntervalSince(lastActivity) < 10 }
    private var seenBells: Int
    private var bellEnd = Date.distantPast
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
        window.show(cellWidth: renderer.cellWidth, cellHeight: renderer.cellHeight, menuHeight: renderer.menuHeight)
        inputMethod = XIMController(display: display, window: window.window)
        if !inputMethod.isAvailable { fputs("dtterm: XIM unavailable; using XLookupString fallback\n", stderr) }

        terminal = TerminalBuffer(columns: settings.columns, rows: settings.rows,
                                  defaultForeground: settings.foreground, defaultBackground: settings.background,
                                  scrollbackLimit: settings.scrollbackLimit,
                                  applicationCursorKeys: settings.applicationCursorKeys,
                                  applicationKeypad: settings.applicationKeypad, autoWrap: settings.autoWrap)
        do {
            process = try PTYProcess(command: settings.command, columns: settings.columns, rows: settings.rows,
                                     loginShell: settings.isLoginShell)
        } catch { throw StartError.pseudoTerminal(error) }
        selection = X11Selection(display: display, window: window.window)
        fontName = settings.fontName
        showsScrollbar = settings.showsScrollbar
        blinksCursor = settings.blinksCursor
        nextBlink = Date().addingTimeInterval(settings.blinkInterval)
        seenBells = terminal.bellCount
    }

    // MARK: The loop

    func run() {
        while isRunning {
            wait()
            // First the question, so that the last output is still read.
            process.checkForEnd()
            readOutput()
            updateBlinking()
            handleEvents()
            if isDirty || textChanged, MonotonicClock.now() >= nextFrame { render() }
            if process.hasEnded, !process.hasMoreOutput { isRunning = false }
        }
        process.terminate()
    }

    /// Sleeps until the shell writes, the X server sends something, or the
    /// next blink or bell deadline: an idle terminal does not wake up.
    private func wait() {
        let timeout = pollTimeout()
        var descriptors = (
            pollfd(fd: process.master, events: Int16(POLLIN | POLLHUP) | process.pendingWriteEvents, revents: 0),
            pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0)
        )
        withUnsafeMutableBytes(of: &descriptors) {
            _ = poll($0.baseAddress!.assumingMemoryBound(to: pollfd.self), 2, timeout)
        }
        if descriptors.0.revents & Int16(POLLOUT) != 0 { process.flushPendingInput() }
    }

    /// Milliseconds; -1 without a deadline.
    private func pollTimeout() -> Int32 {
        // XEventsQueued(QueuedAfterFlush) also sends what is still buffered.
        if process.hasMoreOutput || XEventsQueued(display, 2) > 0 { return 0 }
        if isDirty || textChanged {
            let now = MonotonicClock.now()
            return nextFrame > now ? Int32(min(60_000, (nextFrame - now + 999_999) / 1_000_000)) : 0
        }
        if !isBlinking, !isCursorPhaseOn {
            isCursorPhaseOn = true
            textChanged = true
            return 0
        }
        let deadlines = [isBlinking ? nextBlink : nil, isBellShown ? bellEnd : nil].compactMap { $0 }
        guard let wake = deadlines.min() else { return -1 }
        return Int32(max(0, min(60_000, (wake.timeIntervalSinceNow * 1000).rounded(.up))))
    }

    private func readOutput() {
        let output = process.readAvailable()
        guard !output.isEmpty else { return }
        lastActivity = Date()
        let title = terminal.title
        terminal.feed(bytes: output)
        if terminal.bellCount != seenBells {
            seenBells = terminal.bellCount
            if settings.hasVisualBell { bellEnd = Date().addingTimeInterval(0.12) } else { _ = XBell(display, 0) }
        }
        let replies = terminal.takeResponses()
        if !replies.isEmpty { process.write(replies) }
        scrollbackOffset = 0
        textChanged = true
        if terminal.title != title { window.setTitle(terminal.title) }
    }

    private func updateBlinking() {
        let now = Date()
        if isBlinking, now >= nextBlink {
            isCursorPhaseOn.toggle()
            textChanged = true
            nextBlink = now.addingTimeInterval(settings.blinkInterval)
        }
        if isBellShown != (now < bellEnd) {
            isBellShown.toggle()
            isDirty = true
        }
    }

    // MARK: The screen

    private func render() {
        if isDirty { renderer.invalidate() }
        renderer.draw(terminal, width: width, height: height, scrollbackOffset: scrollbackOffset,
                      selectedRange: selected.map { ($0.start, $0.end) },
                      cursorVisible: !blinksCursor || isCursorPhaseOn, scrollbarDragging: isDraggingScrollbar,
                      showScrollbar: showsScrollbar, overlay: overlay)
        if isBellShown {
            // Brief invert flash without blocking the event loop.
            window.invert(width: width, height: height)
            renderer.invalidate()
        }
        textChanged = false
        isDirty = false
        nextFrame = MonotonicClock.now() + Self.frameInterval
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
        terminal.resize(columns: columns, rows: rows)
        process.resize(columns: columns, rows: rows)
    }

    func setFont(_ name: String) {
        fontName = name
        renderer.setFont(name)
        updateGrid()
    }
}
