public struct SwitchSpec: Equatable, Sendable {
    public var name: String
    public var containerName = ""
    public var positionHints = 0
    public var numberOfRows = 2
    public var locked = false
    public var delete = false
    public var help = HelpInfo()
    public init(name: String) { self.name = name }
}
