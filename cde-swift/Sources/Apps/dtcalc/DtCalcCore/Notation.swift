public enum Notation: Int, CaseIterable, Sendable {
    case engineering, fixed, scientific
    public var name: String { ["engineering", "fixed", "scientific"][rawValue] }
    public var label: String { ["Eng", "Fix", "Sci"][rawValue] }
}
