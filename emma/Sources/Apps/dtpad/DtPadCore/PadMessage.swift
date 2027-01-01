public struct PadMessage: Equatable, Sendable {
    public enum Severity: Sendable { case warning, error }
    public var text: String
    public var severity: Severity
}
