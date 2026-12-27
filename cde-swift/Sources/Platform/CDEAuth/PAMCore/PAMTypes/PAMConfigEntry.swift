public struct PAMConfigEntry: Equatable, Sendable {
    public var type: PAMModuleType
    public var control: PAMControl
    public var modulePath: String
    public var arguments: [String]
    /// Нивото на substack: скоковете и die/done важат само вътре в него.
    public var level: Int
    /// "-" пред вида: липсващ модул не се отбелязва в системния журнал.
    public var quiet: Bool

    public init(type: PAMModuleType, control: PAMControl, modulePath: String,
                arguments: [String] = [], level: Int = 0, quiet: Bool = false) {
        self.type = type; self.control = control; self.modulePath = modulePath
        self.arguments = arguments; self.level = level; self.quiet = quiet
    }
}
