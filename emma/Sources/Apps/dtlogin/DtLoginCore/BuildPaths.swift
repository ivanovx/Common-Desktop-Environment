public struct BuildPaths: Equatable {
    public var installationTop = "/usr/dt"    // EDS_INSTALLATION_TOP
    public var configurationTop = "/etc/dt"   // EDS_CONFIGURATION_TOP
    public var dataTop = "/usr/dt"            // EDS_DATA_TOP
    public var logfilesTop = "/var/dt"        // EDS_LOGFILES_TOP
    public init() {}

    var configSearchPath: String { "\(configurationTop)/config:\(installationTop)/config" }
}
