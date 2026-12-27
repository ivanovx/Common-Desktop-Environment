/// Index of a widget in a WidgetTree. A plain integer: holding one costs no
/// reference counting and cannot form a retain cycle.
public struct WidgetID: Hashable, Sendable {
    public let index: UInt32

    public init(_ index: UInt32) { self.index = index }

    /// "No widget" in the parent and sibling links.
    public static let none = WidgetID(.max)
    public var isNone: Bool { index == .max }
}
