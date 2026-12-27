public struct ControlSpec: Equatable, Sendable {
    public var name: String
    public var type: ControlType = .icon
    public var containerType: ContainerType = .box
    public var containerName = ""
    public var positionHints = 0
    public var icon: String?
    public var alternateIcon: String?
    public var label: String?
    public var pushAction: PanelAction?
    public var pushAnimation: String?
    public var dropAction: PanelAction?
    public var dropAnimation: String?
    public var pushRecall = false
    public var monitorType: MonitorType = .none
    public var clientName: String?
    public var clientGeometry: XGeometry?
    public var fileName: String?
    public var dateFormat: String?
    public var locked = false
    public var delete = false
    public var help = HelpInfo()
    public init(name: String) { self.name = name }
}
