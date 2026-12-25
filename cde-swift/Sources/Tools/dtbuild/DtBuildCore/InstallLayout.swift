import CDEVersion
import Foundation

/// The system the desktop is built for; it picks the defines of the
/// session scripts, as configure did.
public enum Platform: String, CaseIterable {
    case linux, freebsd, openbsd, netbsd, solaris, other

    public static var host: Platform {
        #if os(Linux)
        return .linux
        #elseif os(FreeBSD)
        return .freebsd
        #elseif os(OpenBSD)
        return .openbsd
        #else
        var name = utsname()
        uname(&name)
        let system = withUnsafeBytes(of: &name.sysname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        switch system {
        case "NetBSD": return .netbsd
        case "SunOS": return .solaris
        default: return .other
        }
        #endif
    }

    public var isBSD: Bool { [.freebsd, .openbsd, .netbsd].contains(self) }
}

/// Where everything goes: configure's --prefix and --with-cde-*-dir.
public struct InstallLayout: Equatable {
    /// CDE_INSTALLATION_TOP
    public var prefix = "/usr/dt"
    /// CDE_DATA_TOP; the prefix when nil.
    public var dataTop: String?
    /// CDE_CONFIGURATION_TOP
    public var configTop = "/etc/dt"
    /// CDE_LOGFILES_TOP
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
    public var fontAliasesConf: String { sysconf + "/cde/fontaliases" }
    public var fontAliasesData: String { share + "/cde/fontaliases" }
}

/// Programs the generated scripts call, by the names configure found.
public struct HostTools: Equatable {
    public var ksh = "/bin/ksh"
    public var xrdb = "/usr/bin/xrdb"
    public var sessreg = "sessreg"
    public init() {}

    /// The first of `names` on PATH, as a full path.
    public static func find(_ names: [String], path: String? = ProcessInfo.processInfo.environment["PATH"]) -> String? {
        let dirs = (path ?? "/usr/bin:/bin").split(separator: ":").map(String.init)
        for name in names {
            for dir in dirs where FileManager.default.isExecutableFile(atPath: dir + "/" + name) {
                return dir + "/" + name
            }
        }
        return nil
    }

    public static func detect() -> HostTools {
        var tools = HostTools()
        if let ksh = find(["ksh", "ksh93", "mksh"]) { tools.ksh = ksh }
        if let xrdb = find(["xrdb"]) { tools.xrdb = xrdb }
        return tools
    }
}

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
            ("CDE_CONFIGURATION_TOP", l.configTop), ("CDE_INSTALLATION_TOP", top),
            ("CDE_DATA_TOP", l.data), ("CDE_LOGFILES_TOP", l.logTop),
            ("FONTALIASESCONFDIR", l.fontAliasesConf), ("FONTALIASESDATADIR", l.fontAliasesData),
            ("KORNSHELL", tools.ksh), ("XRDB", tools.xrdb), ("SESSREG", tools.sessreg),
            ("DTSM_CMD1", "\"\(top)/bin/dtaction OpenHomeDir\""),
            ("DTSM_CMD2", "\"\(top)/bin/dtfile -dir ~ -geometry +700+0\""),
            ("DTSM_CMD4", "\"\(top)/bin/dthelpview -helpVolume Intromgr\""),
            ("DTSM_CMD5", "\"\(top)/bin/dtaction Dthelpgen_delay\""),
        ]
        switch platform {
        case .linux: d += [("XPROJECTROOT", "/usr"), ("linux", "1"), ("__linux__", "1")]
        case .freebsd: d += [("FREEBSD", "1"), ("XPROJECTROOT", "/usr/local"), ("__FreeBSD__", "1")]
        case .solaris: d += [("XPROJECTROOT", "/usr"), ("sun", "1")]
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
        case .freebsd: d.append(("PAM_AUTHENTICATION_MODULE", "/usr/local/lib/security/pam_pwauth_suid.so"))
        case .netbsd: d.append(("PAM_AUTHENTICATION_MODULE", "/usr/pkg/lib/security/pam_pwauth_suid.so"))
        default: break
        }
        return d
    }

    /// programs/types, run with -C.
    public var types: [Define] {
        let l = layout
        var d: [Define] = [
            ("XCOMM", "#"), ("CDE_INSTALLATION_TOP", l.prefix), ("CDE_DATA_TOP", l.data),
            ("CDE_CONFIGURATION_TOP", l.configTop), ("CDE_LOGFILES_TOP", l.logTop),
            ("KORNSHELL", tools.ksh), ("DTKORNSHELL", l.prefix + "/bin/dtksh"),
        ]
        if platform == .solaris { d.append(("__sun", "1")) }
        return d
    }

    /// programs/dtopen
    public var dtopen: [Define] {
        let l = layout
        return [("XCOMM", "#"), ("CDE_INSTALLATION_TOP", l.prefix), ("CDE_DATA_TOP", l.data),
                ("CDE_CONFIGURATION_TOP", l.configTop), ("KORNSHELL", tools.ksh)]
    }

    /// programs/dtprintegrate
    public var dtprintegrate: [Define] {
        let l = layout
        return [("XCOMM", "#"), ("CDE_INSTALLATION_TOP", l.prefix), ("CDE_DATA_TOP", l.data),
                ("CDE_CONFIGURATION_TOP", l.configTop), ("DTKORNSHELL", l.bin + "/dtksh"),
                ("KORNSHELL", tools.ksh)]
    }

    /// configure's @NAME@ substitutions for the .in templates.
    public var substitutions: [String: String] {
        let l = layout
        return ["CDE_CONFIGURATION_TOP": l.configTop, "CDE_DATA_TOP": l.data,
                "CDE_LOGFILES_TOP": l.logTop, "CDE_INSTALLATION_TOP": l.prefix, "bindir": l.bin,
                "CDE_VERSION_MAJOR": "\(CDEVersion.major)", "CDE_VERSION_MINOR": "\(CDEVersion.minor)",
                "CDE_VERSION_MICRO": "\(CDEVersion.micro)", "CDE_VERSION_DEV": "",
                "CDE_VERSION": CDEVersion.string, "CDE_AUTHOR": CDEVersion.author]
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

extension Preprocessor {
    /// Runs a template with these defines, as `dtcpp -P [-C] -D...` would.
    public static func generate(_ path: String, defines: [TemplateDefines.Define],
                                comments: Bool = false) throws -> [UInt8] {
        let cpp = Preprocessor()
        cpp.retainComments = comments
        cpp.defineBuiltins()
        for d in defines { cpp.define(d.name, d.value) }
        guard let out = cpp.process(file: path), !cpp.failed else {
            throw GenerateError(path: path, messages: cpp.messages)
        }
        return out
    }

    public struct GenerateError: Error, CustomStringConvertible {
        public let path: String
        public let messages: [String]
        public var description: String { "\(path): " + messages.joined(separator: "; ") }
    }
}
