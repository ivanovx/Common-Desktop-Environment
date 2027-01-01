public struct BoxSpec: Equatable, Sendable {
    public var name: String
    public var containerName = ""
    public var positionHints = 0
    public var locked = false
    public var delete = false
    public init(name: String) { self.name = name }
}
