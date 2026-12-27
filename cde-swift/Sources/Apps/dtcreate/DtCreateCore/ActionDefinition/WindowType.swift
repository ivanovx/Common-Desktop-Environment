/// How the command of an action runs (`CA_WT_*`).
public enum WindowType: Int, CaseIterable, Equatable, Sendable {
    case graphical, terminal, permanentTerminal, noOutput

    public var label: String {
        switch self {
        case .graphical: "Graphical (X-Window)"
        case .terminal: "Terminal (Auto-Close)"
        case .permanentTerminal: "Terminal (Manual Close)"
        case .noOutput: "No Output"
        }
    }

    /// WINDOW_TYPE in the action database.
    public var keyword: String {
        switch self {
        case .graphical, .noOutput: "NO_STDIO"
        case .terminal: "TERMINAL"
        case .permanentTerminal: "PERM_TERMINAL"
        }
    }

    init(keyword: String) {
        switch keyword {
        case "TERMINAL": self = .terminal
        case "PERM_TERMINAL": self = .permanentTerminal
        default: self = .graphical
        }
    }
}
