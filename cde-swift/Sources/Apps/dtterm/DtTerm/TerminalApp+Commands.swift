import DtTermCore
import DtTermSystem
import Foundation
import Glibc

/// The menus and the dialogs.
extension TerminalApp {
    private static let fonts = ["Monospace 10", "Monospace 11", "Monospace 12", "DejaVu Sans Mono 12", "Monospace 14"]

    var overlay: TerminalOverlay? {
        switch dialog {
        case .settings:
            return .dialog(title: "Terminal Options", lines: [
                "Font: \(fontName)  (click to cycle)",
                "Cursor blink: \(blinksCursor ? "On" : "Off")  (click to toggle)",
                "Scrollbar: \(showsScrollbar ? "On" : "Off")  (click to toggle)",
                "Close this dialog with Escape or Return",
            ])
        case .help:
            return .dialog(title: "dtterm Help", lines: [
                "Keyboard input is sent to the PTY child process.",
                "Drag to select; the middle button pastes the selection.",
                "Ctrl+Shift+C copies to CLIPBOARD; Ctrl+Shift+V pastes.",
                "The right button opens a menu with Copy and Paste.",
                "Use the wheel or scrollbar to browse saved output.",
                "Escape or Return closes this help window.",
            ])
        case .about:
            return .dialog(title: "About dtterm", lines: [
                "Common Desktop Environment Terminal",
                "Swift implementation using PangoCairo and Linux PTY.",
                "Escape or Return closes this dialog.",
            ])
        case nil:
            return activeMenu.map { .menu($0) }
        }
    }

    func perform(_ command: TerminalMenu.Command, time: Time) {
        activeMenu = nil
        isDirty = true
        switch command {
        case .newTerminal: openTerminal()
        case .reset: 
            terminal.feed("\u{1b}c")
            clearSelection()
            scrollbackOffset = 0
            process.write([12]) // Ctrl+L: the shell shows its prompt again.
        case .clearScrollback:
            terminal.clearScrollback()
            clearSelection()
            scrollbackOffset = 0
        case .close: isRunning = false
        case .copy: copyToClipboard(time: time)
        case .paste: pasteClipboard(time: time)
        case .pasteSelection: pastePrimary(time: time)
        case .selectAll:
            select((0, 0), (terminal.columns - 1, terminal.historyRows + terminal.rows - 1), time: time)
        case .scrollToTop: scrollbackOffset = terminal.maximumScrollbackOffset
        case .scrollToBottom: scrollbackOffset = 0
        case .toggleScrollbar: toggleScrollbar()
        case .options: dialog = .settings
        case .largerFont: setFont("Monospace 14")
        case .smallerFont: setFont("Monospace 10")
        case .toggleBlinking: blinksCursor.toggle()
        case .contents: dialog = .help
        case .about: dialog = .about
        }
    }

    private func toggleScrollbar() {
        showsScrollbar.toggle()
        updateGrid()
    }

    func clickDialog(y: Int) {
        guard let dialog else { return }
        isDirty = true
        guard dialog == .settings else { self.dialog = nil; return }
        let lineHeight = max(24, renderer.cellHeight + 8)
        let top = (height - 62 - 4 * lineHeight) / 2 + 48
        switch (y - top) / lineHeight {
        case 0:
            let next = Self.fonts.firstIndex(of: fontName).map { ($0 + 1) % Self.fonts.count } ?? 0
            setFont(Self.fonts[next])
        case 1: blinksCursor.toggle()
        case 2: toggleScrollbar()
        default: self.dialog = nil
        }
    }

    /// Opens or closes the menu under a title of the menu bar.
    func toggle(_ menu: TerminalMenu) {
        let next = popup(menu.commands, x: menu.titleRange.lowerBound, y: renderer.menuHeight)
        activeMenu = activeMenu.map { $0.commands == next.commands && $0.y == next.y } == true ? nil : next
        isDirty = true
    }

    /// Opens the menu of the right button at the pointer.
    func openContextMenu(x: Int, y: Int) {
        activeMenu = popup(TerminalMenu.context, x: x + 1, y: y + 1)
        isDirty = true
    }

    private func popup(_ commands: [TerminalMenu.Command?], x: Int, y: Int) -> TerminalPopup {
        let longest = commands.map { $0?.label.count ?? 0 }.max() ?? 0
        let menuWidth = max(110, longest * renderer.cellWidth + 24), itemHeight = max(22, renderer.cellHeight + 8)
        // Inside the window as far as there is room.
        return TerminalPopup(commands: commands, x: max(0, min(x, width - menuWidth - 2)),
                             y: max(0, min(y, height - commands.count * itemHeight - 2)),
                             width: menuWidth, itemHeight: itemHeight, disabled: canCopy ? [] : [.copy], highlighted: nil)
    }

    private func openTerminal() {
        guard let executable = CommandLine.arguments.first, let path = strdup(executable) else { return }
        defer { free(path) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [path, nil]
        // Between fork and exec only calls that are safe there.
        arguments.withUnsafeMutableBufferPointer { arguments in
            guard fork() == 0 else { return }
            _ = execv(path, arguments.baseAddress!)
            _exit(127)
        }
    }
}
