import CDEFreedesktop
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

func splitCommand(_ command: String) -> [String] {
    // Resource commands in CDE are conventionally whitespace-separated. Preserve quoted
    // arguments so paths and arguments with spaces remain usable without invoking a shell.
    var words: [String] = []
    var current = ""
    var quote: Character?
    var escaped = false
    for character in command {
        if escaped { current.append(character); escaped = false; continue }
        if character == "\\" { escaped = true; continue }
        if let activeQuote = quote {
            if character == activeQuote { quote = nil } else { current.append(character) }
        } else if character == "\"" || character == "'" {
            quote = character
        } else if character.isWhitespace {
            if !current.isEmpty { words.append(current); current = "" }
        } else {
            current.append(character)
        }
    }
    if escaped { current.append("\\") }
    if !current.isEmpty { words.append(current) }
    return words
}

func executablePath(_ command: String) -> String? {
    if command.contains("/") { return FileManager.default.isExecutableFile(atPath: command) ? command : nil }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
    for directory in path.split(separator: ":") {
        let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent(command).path
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return nil
}

func defaultWindowManager() -> String {
    var candidates: [String] = []
    if let ownPath = executablePath(CommandLine.arguments[0]) {
        let bin = URL(fileURLWithPath: ownPath).deletingLastPathComponent()
        candidates.append(bin.appendingPathComponent("dtwm-swift").path)
        candidates.append(bin.appendingPathComponent("mwm-swift").path)
        candidates.append(bin.appendingPathComponent("dtwm").path)
        candidates.append(bin.appendingPathComponent("mwm").path)
    }
    if let prefix = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"] {
        let bin = URL(fileURLWithPath: prefix).appendingPathComponent("bin")
        candidates.append(bin.appendingPathComponent("dtwm-swift").path)
        candidates.append(bin.appendingPathComponent("mwm-swift").path)
        candidates.append(bin.appendingPathComponent("dtwm").path)
        candidates.append(bin.appendingPathComponent("mwm").path)
    }
    candidates += [
        "/usr/dt/bin/dtwm-swift", "dtwm-swift",
        "/usr/dt/bin/mwm-swift", "mwm-swift",
        "/usr/dt/bin/dtwm", "dtwm", "/usr/dt/bin/mwm", "mwm",
    ]
    return candidates.first(where: { executablePath($0) != nil }) ?? "dtwm"
}

/// dtwm and mwm draw the front panel themselves: one process less, with a
/// connection, fonts and icons of its own.
func hasBuiltInPanel(_ windowManager: String) -> Bool {
    ["dtwm", "dtwm-swift", "mwm", "mwm-swift"].contains((windowManager as NSString).lastPathComponent)
}
