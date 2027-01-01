/// A process for as long as it lives: the number alone is given to another
/// one later.
public struct ProcessIdentity: Hashable, Sendable {
    public var pid: Int32
    /// When it started, in the unit of the system.
    public var start: Int

    public init(pid: Int32, start: Int) {
        self.pid = pid
        self.start = start
    }
}
