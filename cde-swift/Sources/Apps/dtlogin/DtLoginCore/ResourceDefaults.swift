import CDESystemPaths
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct BuildPaths: Equatable {
    public var installationTop = "/usr/dt"    // CDE_INSTALLATION_TOP
    public var configurationTop = "/etc/dt"   // CDE_CONFIGURATION_TOP
    public var dataTop = "/usr/dt"            // CDE_DATA_TOP
    public var logfilesTop = "/var/dt"        // CDE_LOGFILES_TOP
    public init() {}

    var configSearchPath: String { "\(configurationTop)/config:\(installationTop)/config" }
}

public struct ResourceDefaults: Equatable {
    public var paths = BuildPaths()
    public var serverLine = ":0 Local local \(SystemPaths.current.program("X")) :0"
    public var xrdbProgram = SystemPaths.current.program("xrdb")
    public var cppProgram = "/lib/cpp"
    public var userPath = "/usr/local/bin:/usr/bin:/bin:/usr/bin"
    public var systemPath = "/usr/local/bin:/usr/bin:/bin:/usr/bin"
    public var systemShell = "/bin/sh"
    public var failsafeClient = SystemPaths.current.program("xterm")
    #if os(FreeBSD)
    public var shutdownCommand = "/sbin/shutdown -p now"   // -h оставя машината включена
    #else
    public var shutdownCommand = "/sbin/shutdown -h now"
    #endif
    public var authName = "MIT-MAGIC-COOKIE-1"
    public var sysParmsFile = "/etc/TIMEZONE"
    public var udpPort = "177"                // регистриран XDMCP порт
    public var networkDevice = "/dev/dtremote"
    public var configFileName = "Xconfig"
    public init() {}

    var authDir: String { paths.logfilesTop }
    var session: String { paths.installationTop + "/bin/Xsession" }
    var chooser: String { paths.installationTop + "/bin/dtchooser" }
    var greeter: String { paths.installationTop + "/bin/dtgreet" }
    var keyFile: String { paths.configurationTop + "/Xkeys" }

    /// DEF_PM_PATH / DEF_BM_PATH: конфигурация, после данни; %L, после C.
    func iconSearchPath(first: String, second: String) -> String {
        var parts: [String] = []
        for top in [paths.configurationTop, paths.dataTop] {
            for lang in ["%L", "C"] {
                let base = "\(top)/appconfig/icons/\(lang)/%B"
                parts += ["\(base)%M.\(first)", "\(base)%M.\(second)", base]
            }
        }
        return parts.joined(separator: ":")
    }
    var pmSearchPath: String { iconSearchPath(first: "pm", second: "bm") }
    var bmSearchPath: String { iconSearchPath(first: "bm", second: "pm") }
}
