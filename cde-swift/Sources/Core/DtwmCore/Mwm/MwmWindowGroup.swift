import Foundation

public struct MwmWindowGroup: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let window = Self(rawValue: 1 << 0)
    public static let icon = Self(rawValue: 1 << 1)
    public static let transient = Self(rawValue: 1 << 2)
    public static let `default`: Self = [.window, .icon]
    public static let all: Self = [.window, .icon, .transient]
}
