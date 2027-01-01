public enum PAMControlAction: Equatable, Sendable {
    case ok, done, bad, die, ignore, reset, jump(Int)
}
