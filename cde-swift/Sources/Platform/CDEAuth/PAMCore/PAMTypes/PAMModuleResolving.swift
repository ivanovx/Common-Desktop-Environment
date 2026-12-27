public protocol PAMModuleResolving {
    func module(for entry: PAMConfigEntry) throws -> PAMModule
}
