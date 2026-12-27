/// `-open`: what happens to the terminal after the command.
public enum Lingering: Equatable, Sendable {
    case forever
    case none
    /// Stays when the command ended within this many seconds.
    case ifShorter(Int)

    init(_ seconds: Int) { self = seconds < 0 ? .forever : seconds == 0 ? .none : .ifShorter(seconds) }
}
