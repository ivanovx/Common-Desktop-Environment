public enum CalcMode: Int, CaseIterable, Sendable {
    case financial, logical, scientific
    public var name: String { ["financial", "logical", "scientific"][rawValue] }
    public var label: String { ["Financial", "Logical", "Scientific"][rawValue] }
}
