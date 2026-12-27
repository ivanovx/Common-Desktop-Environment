import DtPanelCore

/// One line of the About page: a name and what it is.
public struct InfoRow: Equatable, Sendable {
    public var name: String
    public var value: String

    public init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}
