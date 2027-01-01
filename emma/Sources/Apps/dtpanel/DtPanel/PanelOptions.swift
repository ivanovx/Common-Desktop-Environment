import Foundation
#if canImport(Glibc)
import Glibc
#endif

struct Options {
    var iconDirs: [String] = []
    var displayName: String?
    var noWM = false          // не публикува EWMH strut; панелът остава фиксиран
    var workspaces: Int?
    var screenshotAfter: Double?   // за автоматични тестове: след N секунди излиза

    /// Nil when the command line is wrong; the reason is already printed.
    static func parse() -> Options? {
        var o = Options()
        var args = Array(CommandLine.arguments.dropFirst())
        func next(_ flag: String) -> String? {
            guard !args.isEmpty else {
                FileHandle.standardError.write(Data("dtpanel: \(flag) needs a value\n".utf8))
                return nil
            }
            return args.removeFirst()
        }
        while !args.isEmpty {
            let a = args.removeFirst()
            switch a {
            case "--icons": guard let v = next(a) else { return nil }; o.iconDirs.append(v)
            case "--display": guard let v = next(a) else { return nil }; o.displayName = v
            case "--workspaces": guard let v = next(a), let n = Int(v), n > 0 else { return nil }; o.workspaces = n
            case "--exit-after": guard let v = next(a), let n = Double(v) else { return nil }; o.screenshotAfter = n
            case "--no-wm": o.noWM = true
            case "-h", "--help": printUsage(); exit(0)
            default:
                FileHandle.standardError.write(Data("dtpanel: unknown option \(a)\n".utf8))
                printUsage()
                return nil
            }
        }
        return o
    }

    private static func printUsage() {
        print("""
        dtpanel - the Front Panel of EDS, in Swift

        Usage: dtpanel [options]
          --icons DIR       one more directory of icons (may be repeated)
          --display NAME    the X display (default: $DISPLAY)
          --workspaces N    a fixed number of workspaces
          --no-wm           does not reserve room for the panel on the screen
          -h, --help        this help
        """)
    }
}
