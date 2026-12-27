public enum NumberBase: Int, CaseIterable, Sendable {
    case binary, octal, decimal, hexadecimal
    public var value: Int { [2, 8, 10, 16][rawValue] }
    /// As resources and session files have them.
    public var name: String { ["binary", "octal", "decimal", "hexadecimal"][rawValue] }
    public var label: String { ["Bin", "Oct", "Dec", "Hex"][rawValue] }
}
