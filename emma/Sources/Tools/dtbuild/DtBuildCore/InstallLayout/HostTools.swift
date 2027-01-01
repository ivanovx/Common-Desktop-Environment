import Foundation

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
