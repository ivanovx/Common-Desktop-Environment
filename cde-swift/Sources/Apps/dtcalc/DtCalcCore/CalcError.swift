/// What the display shows instead of a result.
public struct CalcError: Error, Equatable, Sendable {
    public var text: String
    public init(_ text: String = "Error") { self.text = text }
}
