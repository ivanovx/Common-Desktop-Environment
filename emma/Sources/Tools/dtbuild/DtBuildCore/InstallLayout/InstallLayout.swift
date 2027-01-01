import Foundation

/// Where everything goes: configure's --prefix and --with-cde-*-dir.
public struct InstallLayout: Equatable {
    /// EDS_INSTALLATION_TOP
    public var prefix = "/usr/dt"
    /// EDS_DATA_TOP; the prefix when nil.
    public var dataTop: String?
    /// EDS_CONFIGURATION_TOP
    public var configTop = "/etc/dt"
    /// EDS_LOGFILES_TOP
    public var logTop = "/var/dt"
    /// PAM_CONFDIR; /etc/pam.d for /usr and /usr/local, else PREFIX/etc/pam.d.
    public var pamDir: String?

    public init() {}

    public var data: String { dataTop ?? prefix }
    public var bin: String { prefix + "/bin" }
    public var lib: String { prefix + "/lib" }
    public var include: String { prefix + "/include" }
    public var share: String { prefix + "/share" }
    public var sysconf: String { prefix + "/etc" }
    public var config: String { prefix + "/config" }
    public var pam: String {
        pamDir ?? (prefix == "/usr" || prefix == "/usr/local" ? "/etc/pam.d" : prefix + "/etc/pam.d")
    }
    public var fontAliasesConf: String { sysconf + "/eds/fontaliases" }
    public var fontAliasesData: String { share + "/eds/fontaliases" }
}
