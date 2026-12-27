public struct BuildPaths: Equatable {
    public var installationTop = "/usr/dt"    // CDE_INSTALLATION_TOP
    public var configurationTop = "/etc/dt"   // CDE_CONFIGURATION_TOP
    public var dataTop = "/usr/dt"            // CDE_DATA_TOP
    public var logfilesTop = "/var/dt"        // CDE_LOGFILES_TOP
    public init() {}

    var configSearchPath: String { "\(configurationTop)/config:\(installationTop)/config" }
}
