import CDEFreedesktop
import CDEWork
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

func resourceValue(_ name: String, in files: [URL], resourceDatabase: String? = nil) -> String? {
    var sources: [String] = []
    let environmentFile = ProcessInfo.processInfo.environment["XENVIRONMENT"]
    if let environmentFile,
       let contents = try? String(contentsOfFile: environmentFile, encoding: .utf8) {
        sources.append(contents)
    }
    if let resourceDatabase { sources.append(resourceDatabase) }
    sources += files
        .filter { $0.path != environmentFile }
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    for contents in sources {
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("!") else { continue }
            let pair = line.split(maxSplits: 1, whereSeparator: { $0 == ":" || $0 == "=" })
            guard pair.count == 2,
                  pair[0].trimmingCharacters(in: .whitespaces) == name else { continue }
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
    }
    return nil
}

func currentXResourceDatabase() -> String? {
    guard let xrdb = executablePath("xrdb") else { return nil }
    // Not Foundation's Process: see ShortCommand.
    guard let result = ShortCommand.run(xrdb, ["-query"], capture: true, quietErrors: true),
          result.status ?? 0 == 0 else { return nil }
    return String(data: result.output, encoding: .utf8)
}

func configFiles() -> [URL] {
    let home = userHomeDirectory()
    var files = [home.appendingPathComponent(".Xresources"), home.appendingPathComponent(".Xdefaults")]
    if let xenvironment = ProcessInfo.processInfo.environment["XENVIRONMENT"] {
        files.insert(URL(fileURLWithPath: xenvironment), at: 0)
    }
    let environment = ProcessInfo.processInfo.environment
    let prefix = environment["CDE_INSTALLATION_TOP"]
        ?? executablePath(CommandLine.arguments.first ?? "dtsession-swift")
            .map { URL(fileURLWithPath: $0).deletingLastPathComponent().deletingLastPathComponent().path }
        ?? "/usr/dt"
    let configRoots = (environment["DT_CONFIG_PATH"] ?? "")
        .split(whereSeparator: \.isWhitespace).map(String.init).reversed()
    for root in configRoots {
        files.append(URL(fileURLWithPath: root).appendingPathComponent("dtsession-swift.resources"))
    }
    files.append(URL(fileURLWithPath: prefix).appendingPathComponent("config/dtsession-swift.resources"))
    return files
}
