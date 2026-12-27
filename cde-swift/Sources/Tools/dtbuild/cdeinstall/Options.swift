import CDEVersion
import DtBuildCore
import Foundation

struct Options {
    var command = ""
    var layout = InstallLayout()
    var pam: Bool?
    var languages: [String] = []
    var allLanguages = false
    var miscFixed = false
    var utmpFile: String?
    var wtmpFile: String?
    var allWallpapers = false
    var destdir = ""
    var buildDir: String?
    var source: String?
    var staticSwift = false
    var configuration = "release"

    init(_ arguments: [String]) {
        for arg in arguments {
            let parts = arg.split(separator: "=", maxSplits: 1).map(String.init)
            let key = parts[0], value = parts.count > 1 ? parts[1] : ""
            func path() -> String {
                guard !value.isEmpty else { fail("\(key) needs a value") }
                return value.count > 1 && value.hasSuffix("/") ? String(value.dropLast()) : value
            }
            switch key {
            case "build", "install", "uninstall", "check", "clean": command = key
            case "--prefix": layout.prefix = path()
            case "--data-dir": layout.dataTop = path()
            case "--config-dir": layout.configTop = path()
            case "--state-dir": layout.logTop = path()
            case "--pam-dir": layout.pamDir = path()
            case "--without-pam": pam = false
            case "--with-pam": pam = true
            case "--languages":
                if value == "all" { allLanguages = true } else {
                    languages = value.split(separator: ",").map(String.init)
                }
            case "--misc-fixed": miscFixed = true
            case "--utmp-file": utmpFile = path()
            case "--wtmp-file": wtmpFile = path()
            case "--wallpapers": allWallpapers = value == "all"
            case "--destdir": destdir = value.hasSuffix("/") ? String(value.dropLast()) : value
            case "--build-dir": buildDir = path()
            case "--source": source = path()
            case "--static-swift": staticSwift = true
            case "--debug": configuration = "debug"
            case "-h", "--help": print(usage, terminator: ""); exit(0)
            case "--version": print("cdeinstall (\(CDEVersion.title))\n\(CDEVersion.author)"); exit(0)
            default: fail("unknown argument \(arg)\n\(usage)")
            }
        }
        if command.isEmpty { fail("what to do?\n\(usage)") }
        if ProcessInfo.processInfo.environment["DESTDIR"].map({ !$0.isEmpty }) == true && destdir.isEmpty {
            destdir = ProcessInfo.processInfo.environment["DESTDIR"]!
        }
    }
}

/// The repository: the directory with cde-swift/Package.swift in it.
func findSource(_ given: String?) -> String {
    if let source = given { return absolute(source) }
    var candidates = [FileManager.default.currentDirectoryPath]
    candidates.append((CommandLine.arguments[0] as NSString).deletingLastPathComponent)
    for start in candidates {
        var dir = absolute(start)
        while dir != "/" && !dir.isEmpty {
            if FileManager.default.fileExists(atPath: dir + "/cde-swift/Package.swift")
                && FileManager.default.fileExists(atPath: dir + "/cde/programs") {
                return dir
            }
            dir = (dir as NSString).deletingLastPathComponent
        }
    }
    fail("cannot find the repository; give --source=DIR")
}

func absolute(_ path: String) -> String {
    let full = path.hasPrefix("/") ? path : FileManager.default.currentDirectoryPath + "/" + path
    return (full as NSString).standardizingPath
}
