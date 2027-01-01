import CPAM

/// Стековете на една услуга, след заместването с "other".
public struct PAMServiceConfiguration: Equatable, Sendable {
    public var stacks: [PAMModuleType: [PAMConfigEntry]]
    public init(_ stacks: [PAMModuleType: [PAMConfigEntry]] = [:]) { self.stacks = stacks }
}
