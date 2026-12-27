import CDEGeometry
import MotifGraphics

/// Geometry, state and links of one widget, stored by value.
public struct WidgetNode: Sendable {
    public struct Flags: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let alive = Flags(rawValue: 1 << 0)
        public static let hidden = Flags(rawValue: 1 << 1)
        public static let disabled = Flags(rawValue: 1 << 2)
    }

    public var frame: PixelRect
    public var flags: Flags
    public internal(set) var parent: WidgetID
    public internal(set) var firstChild: WidgetID
    public internal(set) var lastChild: WidgetID
    public internal(set) var nextSibling: WidgetID
    public internal(set) var previousSibling: WidgetID

    public var isHidden: Bool { flags.contains(.hidden) }
    public var isEnabled: Bool { !flags.contains(.disabled) }
}
