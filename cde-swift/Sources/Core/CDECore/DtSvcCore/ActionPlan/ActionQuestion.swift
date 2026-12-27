/// A question for the user before the action starts.
public struct ActionQuestion: Equatable, Sendable {
    public var prompt: String
    /// The argument it fills; nil for an answer that is only text.
    public var argument: Int?
    public var isFile: Bool
}
