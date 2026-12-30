/// The menus of the menu bar.
enum TerminalMenu: Int, CaseIterable {
    case terminal, edit, view, settings, help

    enum Command: String {
        case newTerminal = "New Terminal", reset = "Reset Terminal", clearScrollback = "Clear Scrollback", close = "Close"
        case copy = "Copy", paste = "Paste", pasteSelection = "Paste Selection", selectAll = "Select All"
        case scrollToTop = "Scroll to Top", scrollToBottom = "Scroll to Bottom", toggleScrollbar = "Show Scrollbar"
        case options = "Terminal Options", largerFont = "Font Larger", smallerFont = "Font Smaller"
        case toggleBlinking = "Cursor Blink"
        case contents = "Contents", about = "About dtterm"

        var shortcut: String? {
            switch self {
            case .copy: return "Ctrl+Shift+C"
            case .paste: return "Ctrl+Shift+V"
            case .pasteSelection: return "Shift+Insert"
            default: return nil
            }
        }

        /// The name, and the shortcut in a column of its own.
        var label: String {
            guard let shortcut else { return rawValue }
            return rawValue + String(repeating: " ", count: max(2, 17 - rawValue.count)) + shortcut
        }
    }

    /// The columns of pixels of its title.
    var titleRange: ClosedRange<Int> {
        switch self {
        case .terminal: return 0...89
        case .edit: return 90...143
        case .view: return 144...197
        case .settings: return 198...287
        case .help: return 288...341
        }
    }

    var title: String {
        switch self {
        case .terminal: return "Terminal"
        case .edit: return "Edit"
        case .view: return "View"
        case .settings: return "Settings"
        case .help: return "Help"
        }
    }

    /// nil is a separator.
    var commands: [Command?] {
        switch self {
        case .terminal: return [.newTerminal, nil, .reset, .clearScrollback, nil, .close]
        case .edit: return [.copy, .paste, .pasteSelection, .selectAll]
        case .view: return [.scrollToTop, .scrollToBottom, nil, .toggleScrollbar]
        case .settings: return [.options, .largerFont, .smallerFont, .toggleBlinking]
        case .help: return [.contents, .about]
        }
    }

    static func at(x: Int) -> TerminalMenu? { allCases.first { $0.titleRange.contains(x) } }

    /// The menu of the right mouse button.
    static let context: [Command?] = [.copy, .paste, .pasteSelection, .selectAll, nil, .clearScrollback, .reset, nil, .newTerminal]
}
