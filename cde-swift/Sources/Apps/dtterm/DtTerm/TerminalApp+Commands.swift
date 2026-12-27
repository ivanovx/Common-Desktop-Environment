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
                "Select text with button 1; middle click pastes PRIMARY.",
                "Ctrl+Shift+C copies to CLIPBOARD; Ctrl+Shift+V pastes.",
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
            return activeMenu?.overlay
        }
    }

    func perform(_ command: TerminalMenu.Command, time: Time) {
        activeMenu = nil
        isDirty = true
        switch command {
        case .newTerminal: openTerminal()
        case .reset: process.write(Array("\u{1b}c".utf8))
        case .clearScrollback:
            terminal.clearScrollback()
            scrollbackOffset = 0
        case .close: isRunning = false
        case .copy: copySelection(toClipboard: true, time: time)
        case .paste: selection.pasteClipboard(time: time)
        case .selectAll:
            selected = ((0, 0), (terminal.columns - 1, terminal.historyRows + terminal.rows - 1))
        case .scrollToTop: scrollbackOffset = terminal.maximumScrollbackOffset
        case .scrollToBottom: scrollbackOffset = 0
        case .toggleScrollbar: showsScrollbar.toggle()
        case .options: dialog = .settings
        case .largerFont: setFont("Monospace 14")
        case .smallerFont: setFont("Monospace 10")
        case .toggleBlinking: blinksCursor.toggle()
        case .contents: dialog = .help
        case .about: dialog = .about
        }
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
        case 2: showsScrollbar.toggle()
        default: self.dialog = nil
        }
    }

    func copySelection(toClipboard: Bool, time: Time) {
        guard let selected else { return }
        let text = terminal.text(from: selected.start, to: selected.end)
        if toClipboard { selection.ownClipboard(text, time: time) } else { selection.ownPrimary(text, time: time) }
    }

    func paste(_ text: String) {
        process.write(Array((terminal.bracketedPaste ? "\u{1b}[200~\(text)\u{1b}[201~" : text).utf8))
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
