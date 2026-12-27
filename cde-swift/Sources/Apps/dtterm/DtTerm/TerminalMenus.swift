/// The menus of the menu bar.
enum TerminalMenu: Int, CaseIterable {
    case terminal, edit, view, settings, help

    enum Command: String {
        case newTerminal = "New Terminal", reset = "Reset Terminal", clearScrollback = "Clear Scrollback", close = "Close"
        case copy = "Copy", paste = "Paste", selectAll = "Select All"
        case scrollToTop = "Scroll to Top", scrollToBottom = "Scroll to Bottom", toggleScrollbar = "Show Scrollbar"
        case options = "Terminal Options", largerFont = "Font Larger", smallerFont = "Font Smaller"
        case toggleBlinking = "Cursor Blink"
        case contents = "Contents", about = "About dtterm"
    }

    /// The columns of pixels of its title.
    var titleRange: ClosedRange<Int> {
        switch self {
        case .terminal: return 0...69
        case .edit: return 70...117
        case .view: return 118...167
        case .settings: return 168...254
        case .help: return 255...320
        }
    }

    /// nil is a separator.
    var commands: [Command?] {
        switch self {
        case .terminal: return [.newTerminal, nil, .reset, .clearScrollback, nil, .close]
        case .edit: return [.copy, .paste, .selectAll]
        case .view: return [.scrollToTop, .scrollToBottom, nil, .toggleScrollbar]
        case .settings: return [.options, .largerFont, .smallerFont, .toggleBlinking]
        case .help: return [.contents, .about]
        }
    }

    static func at(x: Int) -> TerminalMenu? { allCases.first { $0.titleRange.contains(x) } }

    var overlay: TerminalOverlay {
        .menu(x: titleRange.lowerBound, width: max(110, titleRange.count + 7),
              items: commands.map { $0?.rawValue ?? "—" })
    }
}

enum TerminalDialog { case settings, help, about }
