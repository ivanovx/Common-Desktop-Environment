public struct FpConfiguration: Sendable {
    public var panel: PanelSpec
    public var boxes: [BoxNode]
    public var workspaceSwitch: SwitchNode?
    public var animations: [String: Animation]
    public var diagnostics: [FpDiagnostic]
}
