import Foundation

/// EDS install locations, which the environment can move.
public enum EDSPaths {
    /// `EDS_INSTALLATION_TOP`, else the directory above this program's bin
    /// when that is an EDS installation, else /usr/dt.
    public static var installation: String { installation(ProcessInfo.processInfo.environment) }
    /// `EDS_CONFIGURATION_TOP`, else /etc/dt.
    public static var configuration: String { configuration(ProcessInfo.processInfo.environment) }

    public static func installation(_ environment: Environment) -> String {
        if let top = environment.nonEmpty("EDS_INSTALLATION_TOP") { return top }
        if let own = executablePath(CommandLine.arguments.first ?? "") {
            let top = URL(fileURLWithPath: own).resolvingSymlinksInPath()
                .deletingLastPathComponent().deletingLastPathComponent().path
            if ["/app-defaults", "/appconfig", "/config"].contains(where: { isDirectory(top + $0) }), top != "/" { return top }
        }
        return "/usr/dt"
    }

    public static func configuration(_ environment: Environment) -> String {
        environment.nonEmpty("EDS_CONFIGURATION_TOP") ?? "/etc/dt"
    }

    /// `_DtQualifyWithFirst`: `relative` in the first of `<config>/config`
    /// and `<install>/config` that has it.
    public static func qualify(_ relative: String) -> String? {
        [configuration, installation].map { $0 + "/config" + relative }.first(where: fileExists)
    }

    static func executablePath(_ argument: String) -> String? {
        if let own = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? Bundle.main.executablePath { return own }
        return argument.contains("/") ? URL(fileURLWithPath: argument).standardizedFileURL.path : nil
    }
}
