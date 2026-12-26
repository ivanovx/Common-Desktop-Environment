// The version and author of the whole desktop: the one place to change them.

public enum CDEVersion {
    /// "0.0.185"
    public static let major = 0
    public static let minor = 0
    public static let micro = 185
    

    public static let string = "\(major).\(minor).\(micro)"
    public static let author = "Ivan Ivanov <me@ivanov.pro>"
    public static let name = "Common Desktop Environment"

    /// "Common Desktop Environment 0.0.185"
    public static var title: String { "\(name) \(string)" }
}
