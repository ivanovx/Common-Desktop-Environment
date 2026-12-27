import CDEFreedesktop
import CDEWork
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

struct SessionOptions {
    var windowManager: String?
    var panel: String?
    /// Background and desktop icons; "none" switches them off.
    var desktop: String?
    var display: String?
    /// -session: current, home, display-current or display-home.
    var session: String?
    /// -norestore: start the system default session, save nothing.
    var noRestore = false
    var windowManagerTimeout = 15
    var windowManagerTimeoutExplicit = false
    var dryRun = false
    var help = false
}

enum SessionError: Error, CustomStringConvertible {
    case usage(String)
    case missingExecutable(String)

    var description: String {
        switch self {
        case .usage(let message): return message
        case .missingExecutable(let path): return "executable not found or not executable: \(path)"
        }
    }
}

func parseArguments(_ args: [String]) throws -> SessionOptions {
    var result = SessionOptions()
    var index = 0
    while index < args.count {
        let option = args[index]
        index += 1
        switch option {
        case "--help", "-h": result.help = true
        case "--dry-run": result.dryRun = true
        case "-norestore", "--norestore": result.noRestore = true
        case "-session", "--session":
            guard index < args.count else { throw SessionError.usage("\(option) requires a value") }
            result.session = args[index]
            index += 1
        case "--wm", "--panel", "--desktop", "--display", "--wm-timeout":
            guard index < args.count else { throw SessionError.usage("\(option) requires a value") }
            let value = args[index]
            index += 1
            switch option {
            case "--wm": result.windowManager = value
            case "--panel": result.panel = value
            case "--desktop": result.desktop = value
            case "--display": result.display = value
            default:
                guard let seconds = Int(value), (1...300).contains(seconds) else {
                    throw SessionError.usage("--wm-timeout must be between 1 and 300 seconds")
                }
                result.windowManagerTimeout = seconds
                result.windowManagerTimeoutExplicit = true
            }
        default: throw SessionError.usage("unknown option: \(option)")
        }
    }
    return result
}

let usage = """
dtsession-swift — Swift session process supervisor (CDE)

Usage: dtsession-swift [--wm COMMAND] [--panel COMMAND] [--desktop COMMAND]
                       [--display NAME] [--wm-timeout SECONDS] [--dry-run]
                       [-session current|home|display-current|display-home]
                       [-norestore]

Reads Dtsession*wmStartupCommand, Dtsession*panelStartupCommand and
Dtsession*desktopStartupCommand ("none" for no desktop icons) from
$XENVIRONMENT, the X resource database, ~/.Xresources, and ~/.Xdefaults.
Defaults to dtwm-swift, then mwm-swift, whose built-in front panel is used: a
separate panel is started only when one is named, or for a window manager that
has none ("none" for no panel at all), after the CDE _DT_WM_READY handshake. Commands
are launched directly (without a shell).
"""
