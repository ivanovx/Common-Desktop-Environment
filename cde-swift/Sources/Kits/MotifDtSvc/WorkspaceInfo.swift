import CX11

/// One workspace as dtwm describes it.
public struct WorkspaceInfo: Equatable, Sendable {
    public var atom: Atom
    /// The name that does not change ("workspace1").
    public var name: String
    public var title: String
    public var backdrop: String
}
