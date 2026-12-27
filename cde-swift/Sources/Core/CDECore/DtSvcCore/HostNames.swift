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
