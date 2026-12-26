import DtTermCore
import DtTermPango
import DtTermSystem
import MotifX11
import Foundation
import Glibc

private enum XEventType {
    static let keyPress: Int32 = 2, buttonPress: Int32 = 4, buttonRelease: Int32 = 5
    static let motion: Int32 = 6, expose: Int32 = 12, configure: Int32 = 22
    static let selectionClear: Int32 = 29, selectionRequest: Int32 = 30
    static let selectionNotify: Int32 = 31, propertyNotify: Int32 = 28, clientMessage: Int32 = 33
}

struct Options {
    var title = "dtterm"
    var geometry: String?
    var font: String?
    var foreground: String?
    var background: String?
    var command: [String] = []
    var resourceOverrides: [String] = []
    var help = false
}

private func parseOptions(_ args: [String]) -> Options {
    var options = Options(), index = 0
    while index < args.count {
        switch args[index] {
        case "-title", "-T": index += 1; if index < args.count { options.title = args[index] }
        case "-geometry", "-geom": index += 1; if index < args.count { options.geometry = args[index] }
        case "-fn", "-font": index += 1; if index < args.count { options.font = args[index] }
        case "-fg", "-foreground": index += 1; if index < args.count { options.foreground = args[index] }
        case "-bg", "-background": index += 1; if index < args.count { options.background = args[index] }
        case "-xrm": index += 1; if index < args.count { options.resourceOverrides.append(args[index]) }
        case "-display": index += 1; if index < args.count { _ = setenv("DISPLAY", args[index], 1) }
        case "-e": options.command = Array(args.dropFirst(index + 1)); return options
        case "-help", "--help": options.help = true
        default: break
        }
        index += 1
    }
    return options
}

private enum MenuDefinition {
    static let labels = ["Terminal", "Edit", "View", "Settings", "Help"]
    static let starts = [0, 70, 118, 168, 255]
    static let ends = [69, 117, 167, 254, 320]
    static let items: [[String]] = [
        ["New Terminal", "—", "Reset Terminal", "Clear Scrollback", "—", "Close"],
        ["Copy", "Paste", "Select All"],
        ["Scroll to Top", "Scroll to Bottom", "—", "Show Scrollbar"],
        ["Terminal Options", "Font Larger", "Font Smaller", "Cursor Blink"],
        ["Contents", "About dtterm"]
    ]
}

enum DialogState: Equatable { case none, settings, help, about }

private func colorIndex(_ value: String?, fallback: Int) -> Int {
    guard let value else { return fallback }
    let names = ["black":0x000000,"red":0xcc0000,"green":0x00aa00,"yellow":0xaa8800,
                 "blue":0x3366cc,"magenta":0xaa44aa,"cyan":0x00aaaa,"white":0xffffff]
    if let rgb = names[value.lowercased()] { return 0x1000000 | rgb }
    let stripped = value.hasPrefix("#") ? String(value.dropFirst()) : value
    if stripped.count == 6, let rgb = Int(stripped, radix: 16) { return 0x1000000 | rgb }
    return fallback
}

private func selectedContains(_ point: (column: Int, row: Int),
                              start: (column: Int, row: Int)?, end: (column: Int, row: Int)?) -> Bool {
    guard let start, let end else { return false }
    let forward = start.row < end.row || (start.row == end.row && start.column <= end.column)
    let low = forward ? start : end, high = forward ? end : start
    if point.row < low.row || point.row > high.row { return false }
    if low.row == high.row { return point.row == low.row && point.column >= low.column && point.column <= high.column }
    if point.row == low.row { return point.column >= low.column }
    if point.row == high.row { return point.column <= high.column }
    return true
}

let options = parseOptions(Array(CommandLine.arguments.dropFirst()))
if options.help {
    print("Usage: dtterm [-display display] [-title title] [-geometry colsxrows] [-font font] [-fg color] [-bg color] [-xrm resource:value] [-e command [args...]]")
    exit(EXIT_SUCCESS)
}
_ = setlocale(LC_CTYPE, "")

// Two malloc arenas are enough for the X thread and the PTY reader; the
// default (eight per core) keeps freed memory in each. The environment wins.
#if os(Linux)
if getenv("MALLOC_ARENA_MAX") == nil { _ = mallopt(M_ARENA_MAX, 2) }
#endif
guard let display = XOpenDisplay(nil) else { fputs("dtterm: cannot open X display\n", stderr); exit(EXIT_FAILURE) }
let screen = XDefaultScreen(display)
let root = XRootWindow(display, screen)
guard let visual = XDefaultVisual(display, screen) else {
    fputs("dtterm: cannot get the X visual\n", stderr); exit(EXIT_FAILURE)
}
let colormap = XDefaultColormap(display, screen)
let white = XWhitePixel(display, screen), black = XBlackPixel(display, screen)

var resources = TerminalResources()
resources.loadFile("/usr/dt/app-defaults/Dtterm")
if let appResourceDir = ProcessInfo.processInfo.environment["XAPPLRESDIR"] {
    resources.loadFile("\(appResourceDir)/Dtterm")
}
let home = FileManager.default.homeDirectoryForCurrentUser.path
resources.loadFile("\(home)/.Xdefaults")
resources.loadFile("\(home)/.Xresources")
if let manager = XResourceManagerString(display) { resources.load(String(cString: manager)) }
if let environment = ProcessInfo.processInfo.environment["XENVIRONMENT"] { resources.loadFile(environment) }
for override in options.resourceOverrides { resources.load(override) }
let fontName = options.font ?? resources.string(["term.font", "font", "fontList", "userFont"], default: "Monospace 11")
let columns = max(20, options.geometry?.split(whereSeparator: { $0 == "x" || $0 == "+" }).compactMap { Int($0) }.first
    ?? resources.integer(["columns"], default: 80))
let rows = max(5, options.geometry?.split(whereSeparator: { $0 == "x" || $0 == "+" }).compactMap { Int($0) }.dropFirst().first
    ?? resources.integer(["rows"], default: 24))
var foreground = colorIndex(options.foreground ?? resources.string(["term.foreground", "foreground"], default: "#cccccc"), fallback: 7)
var background = colorIndex(options.background ?? resources.string(["term.background", "background"], default: "black"), fallback: 0)
let reverseVideo = resources.boolean(["term.reverseVideo", "reverseVideo"], default: false)
if reverseVideo { swap(&foreground, &background) }
let showMenuBar = resources.boolean(["menuBar"], default: true)
let showScrollbarInitially = resources.boolean(["scrollBar", "scrollbar"], default: true)
let visualBellEnabled = resources.boolean(["visualBell"], default: false)
let blinkRateMilliseconds = max(0, resources.integer(["blinkRate"], default: 250))
let shouldBlink = resources.boolean(["cursorBlink"], default: blinkRateMilliseconds > 0) && blinkRateMilliseconds > 0
let applicationCursorKeysDefault = resources.boolean(["appCursorDefault", "applicationCursorKeys"], default: false)
let applicationKeypadDefault = resources.boolean(["appKeypadDefault", "applicationKeypad"], default: false)
let autoWrapDefault = resources.boolean(["autoWrap"], default: true)
let loginShell = resources.boolean(["loginShell", "subprocessLoginShell"], default: false)
let saveLinesResource = resources.string(["saveLines"], default: "4s")
let saveLinesValue = Int(String(saveLinesResource.prefix { $0.isNumber || $0 == "-" })) ?? 4
let scrollbackLimit = min(1_000_000, max(0, saveLinesResource.lowercased().hasSuffix("s")
    ? (saveLinesValue + 1) * rows - rows : saveLinesValue))

DisplayScale.configure(display)
let initialWidth = UInt32(columns * 10 + 18), initialHeight = UInt32(rows * 18 + 26)
let window = XCreateSimpleWindow(display, root, 40, 40, UInt32(DisplayScale.physical(Int(initialWidth))),
                                 UInt32(DisplayScale.physical(Int(initialHeight))), 1, white, black)
let initialTitle = options.title
initialTitle.withCString { _ = XStoreName(display, window, $0) }
let deleteAtom = XInternAtom(display, "WM_DELETE_WINDOW", 0)
var deleteProtocol = deleteAtom
_ = XSetWMProtocols(display, window, &deleteProtocol, 1)
_ = XSelectInput(display, window, Int(ExposureMask | KeyPressMask | StructureNotifyMask | FocusChangeMask |
    ButtonPressMask | ButtonReleaseMask | PointerMotionMask | PropertyChangeMask))

let renderer: PangoRenderer
do { renderer = try PangoRenderer(display: display, window: window, visual: visual, colormap: colormap,
                                  fontName: fontName, width: Int(initialWidth), height: Int(initialHeight),
                                  menuBarVisible: showMenuBar) }
catch { fputs("dtterm: cannot create Pango renderer: \(error)\n", stderr); exit(EXIT_FAILURE) }
var classHint = XClassHint()
"dtterm".withCString { resourceName in
    "Dtterm".withCString { resourceClass in
        classHint.res_name = UnsafeMutablePointer(mutating: resourceName)
        classHint.res_class = UnsafeMutablePointer(mutating: resourceClass)
        _ = XSetClassHint(display, window, &classHint)
    }
}
var sizeHints = XSizeHints()
sizeHints.flags = PMinSize | PResizeInc | PBaseSize
sizeHints.base_width = Int32(DisplayScale.physical(18)); sizeHints.base_height = Int32(DisplayScale.physical(renderer.menuHeight))
sizeHints.min_width = Int32(DisplayScale.physical(18 + renderer.cellWidth * 20))
sizeHints.min_height = Int32(DisplayScale.physical(renderer.menuHeight + renderer.cellHeight * 5))
sizeHints.width_inc = Int32(DisplayScale.physical(renderer.cellWidth)); sizeHints.height_inc = Int32(DisplayScale.physical(renderer.cellHeight))
XSetWMNormalHints(display, window, &sizeHints)
_ = XMapWindow(display, window)

let inputMethod = XIMController(display: display, window: window)
if !inputMethod.isAvailable {
    fputs("dtterm: XIM unavailable; using XLookupString fallback\n", stderr)
}

var terminal = TerminalBuffer(columns: columns, rows: rows,
    defaultForeground: foreground, defaultBackground: background,
    scrollbackLimit: scrollbackLimit, applicationCursorKeys: applicationCursorKeysDefault,
    applicationKeypad: applicationKeypadDefault, autoWrap: autoWrapDefault)
let process: PTYProcess
do { process = try PTYProcess(command: options.command, columns: columns, rows: rows, loginShell: loginShell) }
catch { fputs("dtterm: cannot create pseudo-terminal: \(error)\n", stderr); exit(EXIT_FAILURE) }
let selection = X11Selection(display: display, window: window)
var selectionStart: (column: Int, row: Int)?
var selectionEnd: (column: Int, row: Int)?
var copiedText = ""
var selecting = false
var scrollbackOffset = 0
var showScrollbar = showScrollbarInitially
var cursorBlink = shouldBlink
var cursorPhase = true
/// The cursor stops blinking (and dtterm stops waking up) 10 s after the
/// last key press, click or output.
var lastActivity = Date()
var isBlinking: Bool { cursorBlink && Date().timeIntervalSince(lastActivity) < 10 }
var nextCursorBlink = Date().addingTimeInterval(Double(max(50, blinkRateMilliseconds)) / 1000)
var visualBellUntil = Date.distantPast
var activeMenu: Int?
var dialog: DialogState = .none
var currentFont = fontName
var currentTitle = initialTitle
var lastClick = Date.distantPast
var lastClickPosition: (column: Int, row: Int)?
var clickCount = 0
var scrollbarDragging = false
var windowWidth = Int(initialWidth), windowHeight = Int(initialHeight)
var dirty = true
var running = true
var seenBellCount = terminal.bellCount
var event = XEvent()

func absoluteCell(_ x: Int, _ y: Int) -> (column: Int, row: Int) {
    let column = max(0, min(terminal.columns - 1, x / renderer.cellWidth))
    let visualRow = max(0, min(terminal.rows - 1, (y - renderer.menuHeight) / renderer.cellHeight))
    let row = terminal.historyRows - min(terminal.historyRows, scrollbackOffset) + visualRow
    return (column, row)
}

func render() {
    let overlay: TerminalOverlay?
    switch dialog {
    case .settings:
        overlay = .dialog(title: "Terminal Options", lines: [
            "Font: \(currentFont)  (click to cycle)",
            "Cursor blink: \(cursorBlink ? "On" : "Off")  (click to toggle)",
            "Scrollbar: \(showScrollbar ? "On" : "Off")  (click to toggle)",
            "Close this dialog with Escape or Return"
        ])
    case .help:
        overlay = .dialog(title: "dtterm Help", lines: [
            "Keyboard input is sent to the PTY child process.",
            "Select text with button 1; middle click pastes PRIMARY.",
            "Ctrl+Shift+C copies to CLIPBOARD; Ctrl+Shift+V pastes.",
            "Use the wheel or scrollbar to browse saved output.",
            "Escape or Return closes this help window."
        ])
    case .about:
        overlay = .dialog(title: "About dtterm", lines: [
            "Common Desktop Environment Terminal",
            "Swift implementation using PangoCairo and Linux PTY.",
            "Escape or Return closes this dialog."
        ])
    case .none:
        if let index = activeMenu {
            overlay = .menu(x: MenuDefinition.starts[index], width: max(110, MenuDefinition.ends[index] - MenuDefinition.starts[index] + 8),
                            items: MenuDefinition.items[index])
        } else { overlay = nil }
    }
    let blinkOn = !cursorBlink || cursorPhase
    renderer.draw(terminal, width: windowWidth, height: windowHeight, scrollbackOffset: scrollbackOffset,
                  selectedRange: selectionStart.map { ($0, selectionEnd ?? $0) },
                  cursorVisible: blinkOn, scrollbarDragging: scrollbarDragging,
                  showScrollbar: showScrollbar, overlay: overlay)
    if Date() < visualBellUntil {
        // Brief invert flash without blocking the event loop.
        let gc = XDefaultGC(display, screen)
        _ = XSetFunction(display, gc, GXinvert)
        _ = XFillRectangle(display, window, gc, 0, 0, UInt32(windowWidth), UInt32(windowHeight))
        _ = XSetFunction(display, gc, GXcopy); _ = XFlush(display)
    }
    dirty = false
}

func scrollBy(_ amount: Int) {
    scrollbackOffset = max(0, min(terminal.maximumScrollbackOffset, scrollbackOffset + amount))
    dirty = true
}

func copySelection(toClipboard: Bool, time: Time) {
    guard let start = selectionStart, let end = selectionEnd else { return }
    copiedText = terminal.text(from: start, to: end)
    if toClipboard { selection.ownClipboard(copiedText, time: time) }
    else { selection.ownPrimary(copiedText, time: time) }
}

func resizeGridToCurrentWindow() {
    let contentWidth = max(1, windowWidth - (showScrollbar ? renderer.scrollbarWidth : 0))
    let newColumns = max(2, contentWidth / renderer.cellWidth)
    let newRows = max(2, (windowHeight - renderer.menuHeight) / renderer.cellHeight)
    terminal.resize(columns: newColumns, rows: newRows)
    process.resize(columns: newColumns, rows: newRows)
}

func executeMenuItem(_ menu: Int, _ item: Int, time: Time) {
    activeMenu = nil
    switch (menu, MenuDefinition.items[menu][item]) {
    case (0, "Reset Terminal"):
        process.write(Array("\u{1b}c".utf8))
    case (0, "Clear Scrollback"):
        terminal.clearScrollback(); scrollbackOffset = 0
    case (0, "Close"):
        running = false
    case (0, "New Terminal"):
        if let executable = CommandLine.arguments.first {
            let child = fork()
            if child == 0 {
                let path = strdup(executable)!
                var args: [UnsafeMutablePointer<CChar>?] = [path, nil]
                args.withUnsafeMutableBufferPointer { _ = execv(path, $0.baseAddress!) }
                _exit(127)
            }
        }
    case (1, "Copy"):
        copySelection(toClipboard: true, time: time)
    case (1, "Paste"):
        selection.pasteClipboard(time: time)
    case (1, "Select All"):
        selectionStart = (0, 0); selectionEnd = (terminal.columns - 1, terminal.historyRows + terminal.rows - 1)
    case (2, "Scroll to Top"):
        scrollbackOffset = terminal.maximumScrollbackOffset
    case (2, "Scroll to Bottom"):
        scrollbackOffset = 0
    case (2, "Show Scrollbar"):
        showScrollbar.toggle()
    case (3, "Terminal Options"):
        dialog = .settings
    case (3, "Font Larger"):
        renderer.setFont("Monospace 14"); currentFont = "Monospace 14"
        resizeGridToCurrentWindow()
    case (3, "Font Smaller"):
        renderer.setFont("Monospace 10"); currentFont = "Monospace 10"
        resizeGridToCurrentWindow()
    case (3, "Cursor Blink"):
        cursorBlink.toggle()
    case (4, "Contents"):
        dialog = .help
    case (4, "About dtterm"):
        dialog = .about
    default: break
    }
    dirty = true
}

func handleDialogClick(_ y: Int) {
    let lineHeight = max(24, renderer.cellHeight + 8)
    let boxHeight = dialog == .settings ? 62 + 4 * lineHeight : 62 + 5 * lineHeight
    let top = (windowHeight - boxHeight) / 2 + 48
    let index = (y - top) / lineHeight
    switch dialog {
    case .settings:
        switch index {
        case 0:
            let fonts = ["Monospace 10", "Monospace 11", "Monospace 12", "DejaVu Sans Mono 12", "Monospace 14"]
            let next = (fonts.firstIndex(of: currentFont).map { ($0 + 1) % fonts.count }) ?? 0
            currentFont = fonts[next]; renderer.setFont(currentFont)
            resizeGridToCurrentWindow()
        case 1: cursorBlink.toggle()
        case 2: showScrollbar.toggle()
        default: dialog = .none
        }
    default: dialog = .none
    }
    dirty = true
}

while running {
    // Sleep until the shell writes, the X server sends something, or the
    // next blink or bell deadline: an idle terminal does not wake up.
    // XEventsQueued(QueuedAfterFlush) also sends what is still buffered.
    var descriptors = [pollfd(fd: process.master, events: Int16(POLLIN | POLLHUP) | process.pendingWriteEvents, revents: 0),
                       pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0)]
    var timeout: Int32 = -1
    if dirty || XEventsQueued(display, 2) > 0 {
        timeout = 0
    } else {
        var wake: Date? = isBlinking ? nextCursorBlink : nil
        if !isBlinking && !cursorPhase { cursorPhase = true; dirty = true; timeout = 0 }
        let now = Date()
        if visualBellUntil > now { wake = min(wake ?? visualBellUntil, visualBellUntil) }
        if let wake { timeout = Int32(max(0, min(60_000, (wake.timeIntervalSince(now) * 1000).rounded(.up)))) }
    }
    _ = poll(&descriptors, 2, timeout)
    if descriptors[0].revents & Int16(POLLOUT) != 0 { process.flushPendingInput() }
    // First the question, so that the last output is still read.
    process.checkForEnd()
    let output = process.readAvailable()
    if !output.isEmpty {
        lastActivity = Date()
        let previousTitle = terminal.title
        terminal.feed(bytes: output)
        if terminal.bellCount != seenBellCount {
            seenBellCount = terminal.bellCount
            if visualBellEnabled { visualBellUntil = Date().addingTimeInterval(0.12) }
            else { _ = XBell(display, 0) }
        }
        let replies = terminal.takeResponses(); if !replies.isEmpty { process.write(replies) }
        scrollbackOffset = 0
        dirty = true
        if terminal.title != previousTitle {
            currentTitle = terminal.title
            currentTitle.withCString { _ = XStoreName(display, window, $0) }
        }
    }
    if isBlinking && Date() >= nextCursorBlink {
        cursorPhase.toggle(); dirty = true
        nextCursorBlink = Date().addingTimeInterval(Double(max(50, blinkRateMilliseconds)) / 1000)
    }
    if Date() < visualBellUntil { dirty = true }
    while XPending(display) > 0 {
        XNextEvent(display, &event)
        if XFilterEvent(&event, window) != 0 { continue }
        DisplayScale.toLogical(&event)
        switch Int32(event.type) {
        case 9: inputMethod.setFocus(); dirty = true // FocusIn
        case 10: inputMethod.unsetFocus(); dirty = true // FocusOut
        case XEventType.expose: dirty = true
        case XEventType.configure:
            windowWidth = Int(event.xconfigure.width); windowHeight = Int(event.xconfigure.height)
            renderer.resize(width: windowWidth, height: windowHeight)
            resizeGridToCurrentWindow(); dirty = true
        case XEventType.keyPress:
            lastActivity = Date()
            var keyEvent = event.xkey
            var bytes = [CChar](repeating: 0, count: 256), keysym: KeySym = 0
            var lookupStatus: Int32 = 0
            var count: Int32
            if inputMethod.isAvailable {
                count = bytes.withUnsafeMutableBufferPointer {
                    inputMethod.lookup(event: &keyEvent, buffer: $0.baseAddress!, capacity: Int32($0.count),
                                       keysym: &keysym, status: &lookupStatus) ?? 0
                }
                if lookupStatus == -1 {
                    bytes = [CChar](repeating: 0, count: max(256, Int(count) + 1))
                    count = bytes.withUnsafeMutableBufferPointer {
                        inputMethod.lookup(event: &keyEvent, buffer: $0.baseAddress!, capacity: Int32($0.count),
                                           keysym: &keysym, status: &lookupStatus) ?? 0
                    }
                }
            } else {
                count = bytes.withUnsafeMutableBufferPointer {
                    XLookupString(&keyEvent, $0.baseAddress, Int32($0.count), &keysym, nil)
                }
            }
            let data = Array(bytes.prefix(max(0, Int(count))).map { UInt8(bitPattern: $0) })
            let modifiers = UInt32(keyEvent.state), shift = modifiers & UInt32(ShiftMask) != 0
            let control = modifiers & UInt32(ControlMask) != 0
            if dialog != .none {
                if keysym == 0xff1b || keysym == 0xff0d || keysym == 0xff8d { dialog = .none; dirty = true }
            } else if activeMenu != nil && keysym == 0xff1b { activeMenu = nil; dirty = true }
            else if control && shift && (keysym == 0x43 || keysym == 0x63) { copySelection(toClipboard: true, time: Time(keyEvent.time)) }
            else if control && shift && (keysym == 0x56 || keysym == 0x76) { selection.pasteClipboard(time: Time(keyEvent.time)) }
            else if shift && keysym == 0xff63 { selection.pastePrimary(time: Time(keyEvent.time)) }
            else if keysym == 0xff52 { process.write(Array((terminal.applicationCursorKeys ? "\u{1b}OA" : "\u{1b}[A").utf8)) }
            else if keysym == 0xff54 { process.write(Array((terminal.applicationCursorKeys ? "\u{1b}OB" : "\u{1b}[B").utf8)) }
            else if keysym == 0xff53 { process.write(Array((terminal.applicationCursorKeys ? "\u{1b}OC" : "\u{1b}[C").utf8)) }
            else if keysym == 0xff51 { process.write(Array((terminal.applicationCursorKeys ? "\u{1b}OD" : "\u{1b}[D").utf8)) }
            else if keysym == 0xff50 { process.write(Array("\u{1b}[H".utf8)) }
            else if keysym == 0xff57 { process.write(Array("\u{1b}[F".utf8)) }
            else if keysym == 0xff55 { scrollBy(3) }
            else if keysym == 0xff56 { scrollBy(-3) }
            else if (0xffbe...0xffc9).contains(keysym) {
                let functionKey = Int(keysym - 0xffbe) + 1
                let sequence: String
                if functionKey <= 4 { sequence = "\u{1b}O\(Character(UnicodeScalar(0x4f + functionKey)!))" }
                else { sequence = "\u{1b}[\([15,17,18,19,20,21,23,24][functionKey - 5])~" }
                process.write(Array(sequence.utf8))
            }
            else if (0xffb0...0xffb9).contains(keysym) {
                let digit = Int(keysym - 0xffb0)
                process.write(Array((terminal.applicationKeypad ? "\u{1b}O\(digit == 0 ? "p" : String(UnicodeScalar(0x6f + digit)!))" : String(digit)).utf8))
            }
            else if keysym == 0xff0d || keysym == 0xff8d { process.write([13]) }
            else if keysym == 0xff08 { process.write([127]) }
            else if keysym == 0xff09 { process.write([9]) }
            else if keysym == 0xffff { process.write(Array("\u{1b}[3~".utf8)) }
            else if data.count > 0 { process.write(data) }
        case XEventType.buttonPress:
            lastActivity = Date()
            let button = event.xbutton, x = Int(button.x), y = Int(button.y)
            if dialog != .none { handleDialogClick(y) }
            else if y < renderer.menuHeight, let menu = MenuDefinition.starts.indices.first(where: { x >= MenuDefinition.starts[$0] && x <= MenuDefinition.ends[$0] }) {
                activeMenu = activeMenu == menu ? nil : menu; dirty = true
            } else if let menu = activeMenu {
                let index = (y - renderer.menuHeight) / max(22, renderer.cellHeight + 8)
                if MenuDefinition.items[menu].indices.contains(index), !MenuDefinition.items[menu][index].hasPrefix("—") { executeMenuItem(menu, index, time: Time(button.time)) }
                else { activeMenu = nil; dirty = true }
            } else if showScrollbar && x >= windowWidth - renderer.scrollbarWidth {
                scrollbarDragging = true
                let track = max(1, windowHeight - renderer.menuHeight)
                scrollbackOffset = terminal.maximumScrollbackOffset * (windowHeight - y) / track
                dirty = true
            } else if button.button == 4 { if terminal.mouseTrackingMode == 0 { scrollBy(3) } else { process.write([0x1b,0x5b,0x4d,36,33,33]) } }
            else if button.button == 5 { if terminal.mouseTrackingMode == 0 { scrollBy(-3) } else { process.write([0x1b,0x5b,0x4d,37,33,33]) } }
            else if button.button == 2 { selection.pastePrimary(time: Time(button.time)) }
            else if button.button == 1 {
                let point = absoluteCell(x, y), now = Date()
                if let last = lastClickPosition, last.column == point.column, last.row == point.row,
                   now.timeIntervalSince(lastClick) < 0.45 { clickCount = (clickCount % 3) + 1 }
                else { clickCount = 1 }
                lastClick = now; lastClickPosition = point
                if clickCount == 2, let range = terminal.wordRange(at: point.row, column: point.column) {
                    selectionStart = range.start; selectionEnd = range.end; selecting = false; copySelection(toClipboard: false, time: Time(button.time))
                } else if clickCount == 3, let range = terminal.lineRange(at: point.row) {
                    selectionStart = range.start; selectionEnd = range.end; selecting = false; copySelection(toClipboard: false, time: Time(button.time))
                } else { selectionStart = point; selectionEnd = point; selecting = true }
                dirty = true
            }
        case XEventType.motion:
            let motion = event.xmotion
            if scrollbarDragging {
                let track = max(1, windowHeight - renderer.menuHeight)
                scrollbackOffset = terminal.maximumScrollbackOffset * (windowHeight - Int(motion.y)) / track
                scrollbackOffset = max(0, min(terminal.maximumScrollbackOffset, scrollbackOffset)); dirty = true
            } else if selecting {
                if Int(motion.y) < renderer.menuHeight { scrollBy(1) }
                else if Int(motion.y) >= windowHeight { scrollBy(-1) }
                selectionEnd = absoluteCell(Int(motion.x), Int(motion.y)); dirty = true
            } else if terminal.mouseTrackingMode >= 1002 {
                let p = absoluteCell(Int(motion.x), Int(motion.y))
                process.write(Array("\u{1b}[<35;\(p.column + 1);\(p.row + 1)M".utf8))
            }
        case XEventType.buttonRelease:
            let button = event.xbutton
            if scrollbarDragging { scrollbarDragging = false }
            else if selecting && button.button == 1 {
                selectionEnd = absoluteCell(Int(button.x), Int(button.y)); selecting = false
                copySelection(toClipboard: false, time: Time(button.time))
            }
            dirty = true
        case XEventType.clientMessage:
            if Atom(event.xclient.data.l.0) == deleteAtom { running = false }
        case XEventType.selectionRequest: selection.handle(event.xselectionrequest)
        case XEventType.selectionNotify:
            if let pasted = selection.handlePaste(event.xselection) {
                let payload = terminal.bracketedPaste ? "\u{1b}[200~\(pasted)\u{1b}[201~" : pasted
                process.write(Array(payload.utf8))
            }
            selection.finishPaste(event.xselection)
        case XEventType.propertyNotify:
            if let pasted = selection.handleProperty(event.xproperty) {
                let payload = terminal.bracketedPaste ? "\u{1b}[200~\(pasted)\u{1b}[201~" : pasted
                process.write(Array(payload.utf8))
            }
        case XEventType.selectionClear: selection.handleClear(event.xselectionclear)
        default: break
        }
    }
    if dirty { render() }
    if process.hasEnded { running = false }
}
process.terminate()
_ = XCloseDisplay(display)
