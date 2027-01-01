/// A datatype that the action opens (`FiletypeData`).
public struct Datatype: Equatable, Sendable {
    public var name: String
    public var icon: String
    public var help = ""
    public var printCommand = ""
    /// NAME_PATTERN or PATH_PATTERN; empty when the name does not matter.
    public var pattern = ""
    public var permissions = PermissionPattern()
    public var contents = ""
    public var contentType = ContentType.string
    public var contentStart = 0

    public static let defaultIcon = "Dtdata"

    public init(name: String, icon: String = Datatype.defaultIcon) {
        self.name = name
        self.icon = icon
    }

    /// The text of "Identifying Characteristics" (`ParseAndUpdateID`).
    public var characteristics: String {
        var lines: [String] = []
        if !pattern.isEmpty { lines.append("Name Pattern: " + pattern) }
        lines.append("Permission Pattern: " + permissions.text)
        if !contents.isEmpty { lines.append("Contents: " + contents) }
        return lines.joined(separator: "\n")
    }
}
