/// Which processes the list shows.
public enum ProcessScope: Int, CaseIterable, Sendable {
    case mine, root

    public func contains(_ entry: ProcessEntry, user: UInt32) -> Bool {
        entry.user == (self == .root ? 0 : user)
    }
}
