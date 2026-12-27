public struct DesktopApplication: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var command: [String]
    public var icon: String?
    public var categories: [String]
    public var workingDirectory: String?
    public var runsInTerminal: Bool
}
