// The environment of CDE programs (DtSvc EnvControl.c) and host names
// (DtSvc HostName.c).

import Foundation

public enum HostNames {
    /// Without the domain.
    public static var local: String {
        var buffer = [CChar](repeating: 0, count: 256)
        gethostname(&buffer, 255)
        return short(String(cString: buffer))
    }

    static func short(_ name: String) -> String { String(name.prefix { $0 != "." }) }

    /// The host of a display name; this one for ":0" and "unix:0".
    public static func display(_ name: String?) -> String {
        guard let name, let colon = name.lastIndex(of: ":") else { return local }
        var host = String(name[..<colon])
        if host.hasSuffix(":") { host.removeLast() }
        if let slash = host.lastIndex(of: "/") { host = String(host[host.index(after: slash)...]) }
        return ["", "unix", "local", "localhost"].contains(host) ? local : host
    }

    public static func isLocal(_ name: String) -> Bool {
        if ["localhost", "127.0.0.1", "::1"].contains(name) { return true }
        return short(name).lowercased() == local.lowercased()
    }
}

/// Puts what CDE programs need into an environment.
public struct DesktopEnvironment: Sendable {
    private var original: Environment = [:]

    public init() {}

    /// `_DtEnvControl(DT_ENV_SET)`. `sessionManager` is what the root window
    /// says in SESSION_MANAGER.
    public mutating func prepare(_ environment: inout Environment, sessionManager: String? = nil) {
        original = environment
        let install = CDEPaths.installation(environment), config = CDEPaths.configuration(environment)
        let data = environment.nonEmpty("CDE_DATA_TOP") ?? install, home = environment.home

        let bin = install + "/bin"
        var path = (environment.nonEmpty("PATH") ?? "/usr/bin:/bin").split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        if !path.contains(bin) {
            path.insert(bin, at: path.firstIndex(of: "/usr/bin") ?? 0)
            environment["PATH"] = path.joined(separator: ":")
        }

        func append(_ name: String, _ paths: [String]) {
            let old = (environment[name] ?? "").split(separator: ":").map(String.init)
            environment[name] = (old + paths.filter { !old.contains($0) }).joined(separator: ":")
        }
        append("NLSPATH", ["%L", "C"].map { "\(install)/lib/nls/msg/\($0)/%N.cat" })
        append("XFILESEARCHPATH", [config, data].flatMap { top in ["%L", "C"].map { "\(top)/app-defaults/\($0)/%N" } })

        // %B is the icon name; %M its size, like ".m".
        let places = ["\(home)/.dt/icons", "\(config)/appconfig/icons/%L", "\(config)/appconfig/icons/C",
                      "\(data)/appconfig/icons/%L", "\(data)/appconfig/icons/C"]
        func icons(_ patterns: [String]) -> String {
            places.flatMap { place in patterns.map { "\(place)/\($0)" } }.joined(separator: ":")
        }
        if environment.nonEmpty("XMICONSEARCHPATH") == nil {
            environment["XMICONSEARCHPATH"] = icons(["%B%M.pm", "%B%M.bm", "%B"])
        }
        if environment.nonEmpty("XMICONBMSEARCHPATH") == nil {
            environment["XMICONBMSEARCHPATH"] = icons(["%B%M.bm", "%B%M.pm", "%B"])
        }
        if environment.nonEmpty("SESSION_MANAGER") == nil, let sessionManager, !sessionManager.isEmpty {
            environment["SESSION_MANAGER"] = sessionManager
        }
    }

    /// `_DtEnvControl(DT_ENV_RESTORE_PRE_DT)`: the search paths the user had,
    /// for programs that are not part of CDE. PATH stays.
    public func restore(_ environment: inout Environment) {
        for name in ["NLSPATH", "XFILESEARCHPATH", "XMICONSEARCHPATH", "XMICONBMSEARCHPATH"] {
            environment[name] = original[name]
        }
    }
}
