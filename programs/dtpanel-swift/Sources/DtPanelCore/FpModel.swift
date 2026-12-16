import Foundation

// MARK: - Изброими типове (еквивалент на defines в DataBaseLoad.h)

public enum PanelResolution: Int, Sendable { case high = 0, medium, low, matchDisplay }
public enum ControlBehavior: Int, Sendable { case doubleClick = 0, singleClick }
public enum ControlType: String, Sendable, CaseIterable {
    case blank, busy, icon, client, clock, date, file
}
public enum ContainerType: String, Sendable { case box = "BOX", subpanel = "SUBPANEL", `switch` = "SWITCH" }
public enum MonitorType: String, Sendable { case none, mail, file }

public struct HelpInfo: Equatable, Sendable {
    public var string: String?
    public var volume: String?
    public var topic: String?
    public init(string: String? = nil, volume: String? = nil, topic: String? = nil) {
        self.string = string; self.volume = volume; self.topic = topic
    }
}

/// `PUSH_ACTION` / `DROP_ACTION`: име на действие + аргументи-файлове.
public struct PanelAction: Equatable, Sendable {
    public var name: String
    public var arguments: [String]
    public init(name: String, arguments: [String] = []) {
        self.name = name; self.arguments = arguments
    }
}

public struct AnimationFrame: Equatable, Sendable {
    public var image: String
    public var delayMs: Int
}

public struct Animation: Equatable, Sendable {
    public var name: String
    public var frames: [AnimationFrame]
}

// MARK: - Типизирани записи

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

public struct BoxSpec: Equatable, Sendable {
    public var name: String
    public var containerName = ""
    public var positionHints = 0
    public var locked = false
    public var delete = false
    public var help = HelpInfo()
    public init(name: String) { self.name = name }
}

public struct SubpanelSpec: Equatable, Sendable {
    public var name: String
    public var containerName = ""
    public var controlInstall = true
    public var title: String?
    public var locked = false
    public var delete = false
    public var help = HelpInfo()
    public init(name: String) { self.name = name }
}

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

// MARK: - Резултат след обработка (дървото на панела)

public struct SubpanelNode: Equatable, Sendable {
    public var spec: SubpanelSpec
    public var controls: [ControlSpec]
}

public struct ControlNode: Equatable, Sendable {
    public var control: ControlSpec
    public var subpanel: SubpanelNode?
}

public struct BoxNode: Equatable, Sendable {
    public var spec: BoxSpec
    public var controls: [ControlNode]
}

public struct SwitchNode: Equatable, Sendable {
    public var spec: SwitchSpec
    public var controls: [ControlSpec]
}

public struct FpConfiguration: Sendable {
    public var panel: PanelSpec
    public var boxes: [BoxNode]
    public var workspaceSwitch: SwitchNode?
    public var animations: [String: Animation]
    public var diagnostics: [FpDiagnostic]
}

public enum FpError: Error, CustomStringConvertible {
    case noPanelDefined
    public var description: String {
        switch self {
        case .noPanelDefined: return "Не е намерен нито един PANEL запис в .fp файловете"
        }
    }
}
