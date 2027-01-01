/// What a COMMAND runs in.
public enum WindowType: String, Sendable {
    case noStdio = "NO_STDIO"
    case terminal = "TERMINAL"
    /// The terminal stays after the command ends. The default.
    case permanentTerminal = "PERM_TERMINAL"
}
