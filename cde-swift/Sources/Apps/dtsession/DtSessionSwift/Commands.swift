import CDEFreedesktop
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

/// A program of the desktop: beside this one, where CDE is installed, or
/// else in PATH.
func companion(_ name: String) -> String? {
    var directories: [String] = []
    if let own = ShortCommand.find(CommandLine.arguments[0]) { directories.append((own as NSString).deletingLastPathComponent) }
    if let top = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"], !top.isEmpty { directories.append(top + "/bin") }
    directories.append("/usr/dt/bin")
    return directories.lazy.compactMap { ShortCommand.find($0 + "/" + name) }.first ?? ShortCommand.find(name)
}

/// The path of a program of the desktop, or its name when it is not there:
/// starting it says so then.
func companionPath(_ name: String) -> String { companion(name) ?? name }

private let windowManagers = ["dtwm-swift", "mwm-swift", "dtwm", "mwm"]

func defaultWindowManager() -> String { windowManagers.lazy.compactMap(companion).first ?? "dtwm" }

/// dtwm and mwm draw the front panel themselves: one process less, with a
/// connection, fonts and icons of its own.
func hasBuiltInPanel(_ windowManager: String) -> Bool {
    windowManagers.contains((windowManager as NSString).lastPathComponent)
}
