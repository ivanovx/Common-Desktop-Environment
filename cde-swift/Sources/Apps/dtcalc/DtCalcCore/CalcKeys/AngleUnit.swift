public enum AngleUnit: Int, CaseIterable, Sendable {
    case degrees, gradients, radians
    public var name: String { ["degrees", "gradients", "radians"][rawValue] }
    public var label: String { ["Deg", "Grad", "Rad"][rawValue] }
}
