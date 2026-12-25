import Foundation

public struct MwmContext: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let root = Self(rawValue: 1 << 0)
    public static let icon = Self(rawValue: 1 << 1)
    public static let window = Self(rawValue: 1 << 2)
    public static let frame = Self(rawValue: 1 << 3)
    public static let title = Self(rawValue: 1 << 4)
    public static let client = Self(rawValue: 1 << 5)
    public static let button = Self(rawValue: 1 << 6)
    public static let system = Self(rawValue: 1 << 7)
    public static let minimize = Self(rawValue: 1 << 8)
    public static let maximize = Self(rawValue: 1 << 9)
    public static let resize = Self(rawValue: 1 << 10)
    /// CDE WSM conditional key context. It qualifies a binding but is not a
    /// pointer/window context used by event dispatch.
    public static let ifkey = Self(rawValue: 1 << 11)
}
