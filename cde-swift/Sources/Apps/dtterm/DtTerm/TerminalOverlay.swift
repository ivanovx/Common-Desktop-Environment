/// What lies over the text.
enum TerminalOverlay {
    case menu(TerminalPopup)
    case dialog(title: String, lines: [String])
}
