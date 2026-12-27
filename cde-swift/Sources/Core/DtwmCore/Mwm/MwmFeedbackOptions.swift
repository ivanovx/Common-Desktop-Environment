public struct MwmFeedbackOptions: OptionSet, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let behavior = Self(rawValue: 1 << 0)
    public static let move = Self(rawValue: 1 << 1)
    public static let placement = Self(rawValue: 1 << 2)
    public static let resize = Self(rawValue: 1 << 3)
    public static let restart = Self(rawValue: 1 << 4)
    public static let quit = Self(rawValue: 1 << 5)
    public static let kill = Self(rawValue: 1 << 6)
    public static let all: Self = [.behavior, .move, .placement, .resize, .restart, .quit, .kill]
}
