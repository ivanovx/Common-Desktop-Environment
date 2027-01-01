import EDSVersion
import Foundation

/// The -D options of the .src templates, the same as the Makefiles had.
public struct TemplateDefines {
    public var layout: InstallLayout
    public var platform: Platform
    public var tools: HostTools
    public var utmpFile: String?
    public var wtmpFile: String?

    public init(layout: InstallLayout, platform: Platform, tools: HostTools,
                utmpFile: String? = nil, wtmpFile: String? = nil) {
        self.layout = layout
        self.platform = platform
        self.tools = tools
        self.utmpFile = utmpFile
        self.wtmpFile = wtmpFile
    }

    public typealias Define = (name: String, value: String)

    /// session-files: UTILS_DEFINES, then XCOMM.
    public var session: [Define] {
        let l = layout, top = l.prefix
        var d: [Define] = [
            ("EDS_CONFIGURATION_TOP", l.configTop), ("EDS_INSTALLATION_TOP", top),
            ("EDS_DATA_TOP", l.data), ("EDS_LOGFILES_TOP", l.logTop),
            ("FONTALIASESCONFDIR", l.fontAliasesConf), ("FONTALIASESDATADIR", l.fontAliasesData),
            ("KORNSHELL", tools.ksh), ("XRDB", tools.xrdb), ("SESSREG", tools.sessreg),
            ("DTSM_CMD1", "\"\(top)/bin/dtaction OpenHomeDir\""),
            ("DTSM_CMD2", "\"\(top)/bin/dtfile -dir ~ -geometry +700+0\""),
        ]
        switch platform {
        case .linux: d += [("XPROJECTROOT", "/usr"), ("linux", "1"), ("__linux__", "1")]
        case .freebsd: d += [("FREEBSD", "1"), ("XPROJECTROOT", "/usr/local"), ("__FreeBSD__", "1")]
        case .openbsd: d += [("XPROJECTROOT", "/usr/X11R6"), ("__OpenBSD__", "1")]
        case .netbsd: d += [("XPROJECTROOT", "/usr/X11R7"), ("__NetBSD__", "1")]
        case .other: break
        }
        if platform.isBSD { d.append(("CSRG_BASED", "1")) }
        // The Makefile wrote -DUTMP_FLAG="-u\ FILE": the backslash stays.
        if let utmpFile { d.append(("UTMP_FLAG", "-u\\ \(utmpFile)")) }
        if let wtmpFile { d.append(("WTMP_FLAG", "-w\\ \(wtmpFile)")) }
        d.append(("XCOMM", "#"))
        return d
    }

    /// The PAM services, on top of `session`.
    public func pam(stack: String?) -> [Define] {
        var d = session
        if let stack { d.append((stack, "1")) }
        switch platform {
        case .netbsd: d.append(("PAM_AUTHENTICATION_MODULE", "/usr/pkg/lib/security/pam_pwauth_suid.so"))
        default: break
        }
        return d
    }

    /// config/types, run with -C.
    public var types: [Define] {
        let l = layout
        return [("XCOMM", "#"), ("EDS_INSTALLATION_TOP", l.prefix), ("EDS_DATA_TOP", l.data),
                ("EDS_CONFIGURATION_TOP", l.configTop), ("EDS_LOGFILES_TOP", l.logTop), ("KORNSHELL", tools.ksh)]
    }

    /// eds/programs/dtopen
    public var dtopen: [Define] {
        let l = layout
        return [("XCOMM", "#"), ("EDS_INSTALLATION_TOP", l.prefix), ("EDS_DATA_TOP", l.data),
                ("EDS_CONFIGURATION_TOP", l.configTop), ("KORNSHELL", tools.ksh)]
    }

    /// configure's @NAME@ substitutions for the .in templates.
    public var substitutions: [String: String] {
        let l = layout
        return ["EDS_CONFIGURATION_TOP": l.configTop, "EDS_DATA_TOP": l.data,
                "EDS_LOGFILES_TOP": l.logTop, "EDS_INSTALLATION_TOP": l.prefix, "bindir": l.bin,
                "EDS_VERSION_MAJOR": "\(EDSVersion.major)", "EDS_VERSION_MINOR": "\(EDSVersion.minor)",
                "EDS_VERSION_DEV": "",
                "EDS_VERSION": EDSVersion.string, "EDS_AUTHOR": EDSVersion.author]
    }

    /// Replaces @NAME@ as config.status did; unknown names stay.
    public func substitute(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let at = rest.firstIndex(of: "@") {
            out += rest[..<at]
            let after = rest.index(after: at)
            if let end = rest[after...].firstIndex(of: "@"),
               let value = substitutions[String(rest[after..<end])] {
                out += value
                rest = rest[rest.index(after: end)...]
            } else {
                out += "@"
                rest = rest[after...]
            }
        }
        return out + rest
    }
}
