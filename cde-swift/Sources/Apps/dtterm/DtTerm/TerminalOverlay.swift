import DtTermCore
import DtTermPango
import DtTermSystem

enum TerminalOverlay {
    case menu(x: Int, width: Int, items: [String])
    case dialog(title: String, lines: [String])
}
