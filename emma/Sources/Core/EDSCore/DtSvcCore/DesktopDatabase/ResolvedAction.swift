/// An action after its MAP_ACTION steps, ready to be planned.
public struct ResolvedAction: Equatable, Sendable {
    public var action: Action
    /// The label of the action that was asked for.
    public var label: String
}
