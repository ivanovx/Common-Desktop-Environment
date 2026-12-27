import DtTermCore
import DtTermSystem
import Foundation
import MotifX11

/// The events of the window.
extension TerminalApp {
    func handleEvents() {
        var event = XEvent()
        while XPending(display) > 0 {
            XNextEvent(display, &event)
            if XFilterEvent(&event, window.window) != 0 { continue }
            DisplayScale.toLogical(&event)
            handle(&event)
        }
    }

    private func handle(_ event: inout XEvent) {
        switch event.type {
        case XEventKind.focusIn:
            inputMethod.setFocus()
            isDirty = true
        case XEventKind.focusOut:
            inputMethod.unsetFocus()
            isDirty = true
        case XEventKind.expose: isDirty = true
        case XEventKind.configureNotify:
            width = Int(event.xconfigure.width)
            height = Int(event.xconfigure.height)
            renderer.resize(width: width, height: height)
            updateGrid()
            isDirty = true
        case XEventKind.keyPress: keyPressed(event.xkey)
        case XEventKind.buttonPress: buttonPressed(event.xbutton)
        case XEventKind.motionNotify: pointerMoved(x: Int(event.xmotion.x), y: Int(event.xmotion.y))
        case XEventKind.buttonRelease: buttonReleased(event.xbutton)
        case XEventKind.clientMessage: if window.isCloseRequest(event.xclient) { isRunning = false }
        case XEventKind.selectionRequest: selection.handle(event.xselectionrequest)
        case XEventKind.selectionNotify:
            if let text = selection.handlePaste(event.xselection) { paste(text) }
            selection.finishPaste(event.xselection)
        case XEventKind.propertyNotify:
            if let text = selection.handleProperty(event.xproperty) { paste(text) }
        case XEventKind.selectionClear: selection.handleClear(event.xselectionclear)
        default: break
        }
    }

    // MARK: Keyboard

    private func keyPressed(_ event: XKeyEvent) {
        lastActivity = Date()
        let (key, text) = lookup(event)
        let time = Time(event.time)
        let hasShift = event.state & UInt32(ShiftMask) != 0, hasControl = event.state & UInt32(ControlMask) != 0
        if dialog != nil {
            guard [XKey.escape, XKey.enter, XKey.keypadEnter].contains(key) else { return }
            dialog = nil
            isDirty = true
        } else if activeMenu != nil, key == XKey.escape {
            activeMenu = nil
            isDirty = true
        } else if hasControl, hasShift, key == KeySym(XK_C) || key == KeySym(XK_c) {
            copySelection(toClipboard: true, time: time)
        } else if hasControl, hasShift, key == KeySym(XK_V) || key == KeySym(XK_v) {
            selection.pasteClipboard(time: time)
        } else if hasShift, key == XKey.insert {
            selection.pastePrimary(time: time)
        } else if key == XKey.pageUp {
            scroll(by: 3)
        } else if key == XKey.pageDown {
            scroll(by: -3)
        } else if let bytes = KeySequence.bytes(for: key, applicationCursorKeys: terminal.applicationCursorKeys,
                                                applicationKeypad: terminal.applicationKeypad) {
            process.write(bytes)
        } else if !text.isEmpty {
            process.write(text)
        }
    }

    /// The key and what it types, through the input method when there is one.
    private func lookup(_ event: XKeyEvent) -> (key: KeySym, text: [UInt8]) {
        var event = event, key: KeySym = 0, status: Int32 = 0
        var buffer = [CChar](repeating: 0, count: 256)
        func read() -> Int {
            let count = buffer.withUnsafeMutableBufferPointer { bytes -> Int32 in
                guard inputMethod.isAvailable else {
                    return XLookupString(&event, bytes.baseAddress, Int32(bytes.count), &key, nil)
                }
                return inputMethod.lookup(event: &event, buffer: bytes.baseAddress!, capacity: Int32(bytes.count),
                                          keysym: &key, status: &status) ?? 0
            }
            return max(0, Int(count))
        }
        var count = read()
        if inputMethod.isAvailable, status == -1 { // XBufferOverflow
            buffer = [CChar](repeating: 0, count: max(256, count + 1))
            count = read()
        }
        return (key, buffer.prefix(count).map { UInt8(bitPattern: $0) })
    }

    // MARK: Mouse

    private func buttonPressed(_ button: XButtonEvent) {
        lastActivity = Date()
        let x = Int(button.x), y = Int(button.y), time = Time(button.time)
        if dialog != nil {
            clickDialog(y: y)
        } else if y < renderer.menuHeight, let menu = TerminalMenu.at(x: x) {
            activeMenu = activeMenu == menu ? nil : menu
            isDirty = true
        } else if let menu = activeMenu {
            clickMenu(menu, y: y, time: time)
        } else if showsScrollbar, x >= width - renderer.scrollbarWidth {
            isDraggingScrollbar = true
            scrollTo(y: y)
            isDirty = true
        } else {
            switch button.button {
            case 1: startSelection(at: position(x, y), time: time)
            case 2: selection.pastePrimary(time: time)
            case 4: turnWheel(3, code: 36)
            case 5: turnWheel(-3, code: 37)
            default: break
            }
        }
    }

    private func clickMenu(_ menu: TerminalMenu, y: Int, time: Time) {
        let index = (y - renderer.menuHeight) / max(22, renderer.cellHeight + 8)
        if menu.commands.indices.contains(index), let command = menu.commands[index] {
            perform(command, time: time)
        } else {
            activeMenu = nil
            isDirty = true
        }
    }

    private func turnWheel(_ lines: Int, code: UInt8) {
        if terminal.mouseTrackingMode == 0 { scroll(by: lines) } else { process.write([0x1b, 0x5b, 0x4d, code, 33, 33]) }
    }

    /// One click starts a selection, two take the word, three the line.
    private func startSelection(at point: Position, time: Time) {
        let now = Date()
        var count = 1
        if let last = lastClick, last.position == point, now.timeIntervalSince(last.time) < 0.45 { count = last.count % 3 + 1 }
        lastClick = (now, point, count)
        isDirty = true
        let range = count == 2 ? terminal.wordRange(at: point.row, column: point.column)
            : count == 3 ? terminal.lineRange(at: point.row) : nil
        isSelecting = range == nil
        selected = range.map { ($0.start, $0.end) } ?? (point, point)
        if range != nil { copySelection(toClipboard: false, time: time) }
    }

    private func pointerMoved(x: Int, y: Int) {
        if isDraggingScrollbar {
            scrollTo(y: y)
            textChanged = true
        } else if isSelecting {
            if y < renderer.menuHeight { scroll(by: 1) } else if y >= height { scroll(by: -1) }
            selected?.end = position(x, y)
            textChanged = true
        } else if terminal.mouseTrackingMode >= 1002 {
            let point = position(x, y)
            process.write(Array("\u{1b}[<35;\(point.column + 1);\(point.row + 1)M".utf8))
        }
    }

    private func buttonReleased(_ button: XButtonEvent) {
        if isDraggingScrollbar {
            isDraggingScrollbar = false
        } else if isSelecting, button.button == 1 {
            selected?.end = position(Int(button.x), Int(button.y))
            isSelecting = false
            copySelection(toClipboard: false, time: Time(button.time))
        }
        textChanged = true
    }

    private func scrollTo(y: Int) {
        let track = max(1, height - renderer.menuHeight)
        scrollbackOffset = max(0, min(terminal.maximumScrollbackOffset,
                                      terminal.maximumScrollbackOffset * (height - y) / track))
    }

    /// The character under the pointer; rows count from the oldest saved line.
    private func position(_ x: Int, _ y: Int) -> Position {
        let column = max(0, min(terminal.columns - 1, x / renderer.cellWidth))
        let row = max(0, min(terminal.rows - 1, (y - renderer.menuHeight) / renderer.cellHeight))
        return (column, terminal.historyRows - min(terminal.historyRows, scrollbackOffset) + row)
    }
}
