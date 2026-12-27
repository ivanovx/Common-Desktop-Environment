public struct PanelSpec: Equatable, Sendable {
    public var name: String
    public var geometry: XGeometry?
    public var displayHandles = true
    public var displayMenu = true
    public var displayMinimize = true
    public var resolution: PanelResolution = .matchDisplay
    public var controlBehavior: ControlBehavior = .doubleClick
    public var displayControlLabels = false
    public var subpanelUnpost = true
    public var locked = false
    public var help = HelpInfo()
    public init(name: String) { self.name = name }
}
