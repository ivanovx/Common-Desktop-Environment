import DtTermCore
import DtTermSystem
import Foundation
import MotifX11

/// The events of the window.
extension TerminalApp {
    func handle(_ event: inout XEvent) {
        // The input method takes some for itself.
        if XFilterEvent(&event, window.window) != 0 { return }
        DisplayScale.toLogical(&event)
        switch event.type {
        case XEventKind.focusIn:
            inputMethod.setFocus()
            focusChanged(true, event.xfocus)
        case XEventKind.focusOut:
            inputMethod.unsetFocus()
            focusChanged(false, event.xfocus)
        case XEventKind.expose: isDirty = true
        case XEventKind.configureNotify:
            sizeChanged(width: Int(event.xconfigure.width), height: Int(event.xconfigure.height))
        case XEventKind.keyPress: keyPressed(event.xkey)
        case XEventKind.buttonPress: buttonPressed(event.xbutton)
        case XEventKind.motionNotify: pointerMoved(x: Int(event.xmotion.x), y: Int(event.xmotion.y))
        case XEventKind.buttonRelease: buttonReleased(event.xbutton)
        case XEventKind.clientMessage: if window.isCloseRequest(event.xclient) { isRunning = false }
        case XEventKind.selectionRequest: selection.handle(event.xselectionrequest)
        case XEventKind.selectionNotify:
            if let text = selection.handlePaste(event.xselection) { paste(text) }
        case XEventKind.propertyNotify:
            if let text = selection.handleProperty(event.xproperty) { paste(text) }
        case XEventKind.selectionClear: selection.handleClear(event.xselectionclear)
        default: break
        }
    }

    /// Not for a grab of the keyboard, which ends soon, nor for the pointer.
    private func focusChanged(_ focus: Bool, _ event: XFocusChangeEvent) {
        guard event.mode == NotifyNormal || event.mode == NotifyWhileGrabbed, event.detail != NotifyPointer else { return }
        hasFocus = focus
        if !focus, activeMenu != nil {
            activeMenu = nil
            isDirty = true
        }
        showCursor()
        textChanged = true
    }

    // MARK: Keyboard

    private func keyPressed(_ event: XKeyEvent) {
        showCursor()
        let (key, text) = lookup(event)
        let time = Time(event.time)
        let hasShift = event.state & UInt32(ShiftMask) != 0, hasControl = event.state & UInt32(ControlMask) != 0
        if dialog != nil {
            guard [XKey.escape, XKey.enter, XKey.keypadEnter].contains(key) else { return }
            dialog = nil
            isDirty = true
        } else if activeMenu != nil {
            // Shift, Control and the like alone do not close it.
            guard !(0xFFE1...0xFFEE).contains(key) else { return }
            activeMenu = nil
            isDirty = true
        } else if hasControl, hasShift, XShortcut.isLetter("c", key, event, display) {
            copyToClipboard(time: time)
        } else if hasControl, hasShift, XShortcut.isLetter("v", key, event, display) {
            pasteClipboard(time: time)
        } else if hasControl, key == XKey.insert {
            copyToClipboard(time: time)
        } else if hasShift, key == XKey.insert {
            pastePrimary(time: time)
        } else if key == XKey.pageUp || key == XKey.pageDown, hasShift || !isFullScreenProgram {
            let page = max(1, terminal.rows - 1)
            scroll(by: key == XKey.pageUp ? page : -page)
        } else if let bytes = KeySequence.bytes(for: key, applicationCursorKeys: terminal.applicationCursorKeys) {
            type(bytes)
        } else if hasControl, case let letter = XShortcut.latin(key, event, display), letter != key {
            // Ctrl+C, Ctrl+D and the others while the keyboard writes Cyrillic.
            type([UInt8(letter) & 0x1f])
        } else if !text.isEmpty {
            // Alt sends ESC before the character.
            type(event.state & UInt32(Mod1Mask) != 0 ? [0x1b] + text : text)
        }
    }

    /// vi or less: Page Up and Page Down are for it.
    private var isFullScreenProgram: Bool { terminal.isAlternateScreen || terminal.applicationCursorKeys }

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
        showCursor()
        let x = Int(button.x), y = Int(button.y), time = Time(button.time)
        if dialog != nil {
            clickDialog(y: y)
        } else if button.button == 4 || button.button == 5 {
            guard activeMenu == nil else { return }
            turnWheel(button.button == 4 ? 1 : -1, x: x, y: y)
        } else if let menu = activeMenu, menu.contains(x: x, y: y) {
            clickMenu(menu, x: x, y: y, time: time)
        } else if y < renderer.menuHeight, let menu = TerminalMenu.at(x: x) {
            toggle(menu)
        } else if button.button == 3 {
            // The keys, Escape too, must come to the menu.
            if !hasFocus { window.activate(time: time) }
            openContextMenu(x: x, y: y)
        } else if let menu = activeMenu {
            clickMenu(menu, x: x, y: y, time: time)
        } else if button.button == 1, showsScrollbar, x >= width - renderer.scrollbarWidth {
            isDraggingScrollbar = true
            scrollTo(y: y)
            isDirty = true
        } else {
            switch button.button {
            case 1: startSelection(at: position(x, y), time: time)
            case 2: pastePrimary(time: time)
            default: break
            }
        }
    }

    private func clickMenu(_ menu: TerminalPopup, x: Int, y: Int, time: Time) {
        if let index = menu.item(x: x, y: y), let command = menu.commands[index] {
            perform(command, time: time)
        } else if !menu.contains(x: x, y: y) {
            activeMenu = nil
            isDirty = true
        }
    }

    /// `direction` 1 is up. A program that wants the mouse gets the wheel; one
    /// that has the whole screen, such as less, gets arrows.
    private func turnWheel(_ direction: Int, x: Int, y: Int) {
        if terminal.mouseTrackingMode != 0 {
            let button = direction > 0 ? 64 : 65
            let column = max(1, min(terminal.columns, x / renderer.cellWidth + 1))
            let row = max(1, min(terminal.rows, (y - renderer.menuHeight) / renderer.cellHeight + 1))
            if terminal.mouseSGR {
                process.write(Array("\u{1b}[<\(button);\(column);\(row)M".utf8))
            } else {
                process.write([0x1b, 0x5b, 0x4d, UInt8(button + 32), UInt8(min(255, column + 32)), UInt8(min(255, row + 32))])
            }
        } else if terminal.isAlternateScreen {
            let arrow = KeySequence.bytes(for: direction > 0 ? XKey.up : XKey.down, applicationCursorKeys: terminal.applicationCursorKeys)
            process.write(Array(repeating: arrow ?? [], count: 3).flatMap { $0 })
        } else {
            scroll(by: 3 * direction)
        }
    }

    private func pointerMoved(x: Int, y: Int) {
        if let menu = activeMenu {
            let item = menu.item(x: x, y: y)
            guard item != menu.highlighted else { return }
            activeMenu?.highlighted = item
            isDirty = true
        } else if isDraggingScrollbar {
            scrollTo(y: y)
            textChanged = true
        } else if isSelecting {
            if y < renderer.menuHeight { scroll(by: 1) } else if y >= height { scroll(by: -1) }
            extendSelection(to: position(x, y))
        }
    }

    private func buttonReleased(_ button: XButtonEvent) {
        if isDraggingScrollbar {
            isDraggingScrollbar = false
        } else if isSelecting, button.button == 1 {
            extendSelection(to: position(Int(button.x), Int(button.y)))
            finishSelection(time: Time(button.time))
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
