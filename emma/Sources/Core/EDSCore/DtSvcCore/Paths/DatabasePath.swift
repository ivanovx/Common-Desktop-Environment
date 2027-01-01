import Foundation

/// The directories holding `*.dt` files, most important first
/// (`_DtGetDatabaseDirPaths`).
public enum DatabasePath {
    public static func directories(_ environment: Environment = ProcessInfo.processInfo.environment) -> [String] {
        let configuration = EDSPaths.configuration(environment), home = environment.home
        let data = environment.nonEmpty("EDS_DATA_TOP") ?? EDSPaths.installation(environment)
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
