public struct StaticPAMModuleResolver: PAMModuleResolving {
    private let modules: [String: PAMModule]
    public init(modules: [String: PAMModule]) { self.modules = modules }
    public func module(for entry: PAMConfigEntry) throws -> PAMModule {
        guard let module = modules[entry.modulePath] else { throw PAMStatus.moduleUnknown }
        return module
    }
}
