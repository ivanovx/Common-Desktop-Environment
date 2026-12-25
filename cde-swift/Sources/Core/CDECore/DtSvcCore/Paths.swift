// Where CDE is installed and where its databases are (DtSvc DbUtil.c,
// DtsInit.c).

import Foundation

public typealias Environment = [String: String]

/// CDE install locations, which the environment can move.
public enum CDEPaths {
    /// `CDE_INSTALLATION_TOP`, else the directory above this program's bin
    /// when that is a CDE installation, else /usr/dt.
    public static var installation: String { installation(ProcessInfo.processInfo.environment) }
    /// `CDE_CONFIGURATION_TOP`, else /etc/dt.
    public static var configuration: String { configuration(ProcessInfo.processInfo.environment) }

    public static func installation(_ environment: Environment) -> String {
        if let top = environment.nonEmpty("CDE_INSTALLATION_TOP") { return top }
        if let own = executablePath(CommandLine.arguments.first ?? "") {
            let top = URL(fileURLWithPath: own).resolvingSymlinksInPath()
                .deletingLastPathComponent().deletingLastPathComponent().path
            if ["/app-defaults", "/appconfig", "/config"].contains(where: { isDirectory(top + $0) }), top != "/" { return top }
        }
        return "/usr/dt"
    }

    public static func configuration(_ environment: Environment) -> String {
        environment.nonEmpty("CDE_CONFIGURATION_TOP") ?? "/etc/dt"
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

public extension Dictionary where Key == String, Value == String {
    /// The value of a variable that is set to something.
    func nonEmpty(_ name: String) -> String? {
        guard let value = self[name], !value.isEmpty else { return nil }
        return value
    }

    var home: String { nonEmpty("HOME") ?? NSHomeDirectory() }
}

/// The parts of `$LANG` that %L, %l, %t and %c stand for.
public struct LocaleParts: Equatable, Sendable {
    public var full = "C", language = "C", territory = "", codeset = ""

    public init(_ lang: String?) {
        guard let lang, !lang.isEmpty else { return }
        full = lang
        var rest = Substring(lang)
        if let dot = rest.firstIndex(of: ".") {
            codeset = String(rest[rest.index(after: dot)...])
            rest = rest[..<dot]
        }
        if let underscore = rest.firstIndex(of: "_") {
            territory = String(rest[rest.index(after: underscore)...])
            rest = rest[..<underscore]
        }
        language = String(rest)
    }

    public func expand(_ path: String) -> String {
        var result = "", percent = false
        for c in path {
            if percent {
                percent = false
                switch c {
                case "L": result += full
                case "l": result += language
                case "t": result += territory
                case "c": result += codeset
                case "%": result += "%"
                default: result += "%\(c)"
                }
            } else if c == "%" {
                percent = true
            } else {
                result.append(c)
            }
        }
        return percent ? result + "%" : result
    }
}

/// The directories holding `*.dt` files, most important first
/// (`_DtGetDatabaseDirPaths`).
public enum DatabasePath {
    public static func directories(_ environment: Environment = ProcessInfo.processInfo.environment) -> [String] {
        let configuration = CDEPaths.configuration(environment), home = environment.home
        let data = environment.nonEmpty("CDE_DATA_TOP") ?? CDEPaths.installation(environment)
        let types = "/appconfig/types"
        let templates: [String]
        if let path = environment.nonEmpty("DTDATABASESEARCHPATH") {
            templates = path.split(separator: ",").map { String($0).trimmedBlanks }
        } else {
            templates = ["\(home)/.dt/types/%L", "\(home)/.dt/types",
                         "\(configuration)\(types)/%L", "\(configuration)\(types)",
                         "\(data)\(types)/%L", "\(data)\(types)"]
        }
        let locale = LocaleParts(environment["LANG"])
        var seen = Set<String>(), result: [String] = []
        for template in templates {
            // The databases are installed only for some languages. Beyond what
            // C did, "C" stands in for a language that has no directory.
            var candidates = [locale.expand(template)]
            if candidates[0] != template { candidates.append(LocaleParts("C").expand(template)) }
            for path in candidates {
                guard path.hasPrefix("/"), let directory = opendir(path) else { continue }
                closedir(directory)
                if seen.insert(path).inserted { result.append(path) }
                break
            }
        }
        return result
    }

    /// The files of the directories, in the order they are read.
    public static func files(in directories: [String], suffix: String = ".dt") -> [String] {
        directories.flatMap { directory in
            ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
                .filter { $0.hasSuffix(suffix) && !$0.hasPrefix(".") }
                .sorted()
                .map { directory + "/" + $0 }
        }
    }
}

// MARK: - files

func fileStatus(_ path: String) -> stat? {
    var status = stat()
    return stat(path, &status) == 0 ? status : nil
}

func linkStatus(_ path: String) -> stat? {
    var status = stat()
    return lstat(path, &status) == 0 ? status : nil
}

extension stat {
    var kind: mode_t { st_mode & S_IFMT }
    var isDirectory: Bool { kind == S_IFDIR }
    var isRegular: Bool { kind == S_IFREG }
}

func fileExists(_ path: String) -> Bool { fileStatus(path) != nil }
func isDirectory(_ path: String) -> Bool { fileStatus(path)?.isDirectory ?? false }

/// The first `name` along `path` that can be run; a name with a slash is
/// taken as it is (relative to `directory`).
public func findExecutable(_ name: String, path: String?, directory: String? = nil) -> String? {
    func runs(_ path: String) -> Bool { access(path, X_OK) == 0 && !isDirectory(path) }
    guard !name.isEmpty else { return nil }
    if name.contains("/") {
        let full = name.hasPrefix("/") ? name : (directory.map { $0 + "/" } ?? "") + name
        return runs(full) ? full : nil
    }
    return (path ?? "/usr/bin:/bin").split(separator: ":", omittingEmptySubsequences: false)
        .map { ($0.isEmpty ? "." : $0) + "/" + name }.first(where: runs)
}
