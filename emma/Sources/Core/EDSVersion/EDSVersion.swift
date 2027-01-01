// The version and author of the whole desktop: the one place to change them.

public enum EDSVersion {
    /// The year and the month of the release: "2026.12"
    public static let major = 2026
    public static let minor = 12

    public static let string = "\(major).\(minor)"
    public static let author = "Ivan Ivanov <me@ivanov.pro>"
    public static let copyright = "Copyright (c) 2026 Ivan Ivanov"
    public static let name = "Emma Desktop System"
    public static let shortName = "EDS"

    /// "Emma Desktop System 2026.12"
    public static var title: String { "\(name) \(string)" }
}
