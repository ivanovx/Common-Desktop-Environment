public struct SubpanelSpec: Equatable, Sendable {
    public var name: String
    public var containerName = ""
    public var controlInstall = true
    public var title: String?
    public var locked = false
    public var delete = false
    public init(name: String) { self.name = name }
}
