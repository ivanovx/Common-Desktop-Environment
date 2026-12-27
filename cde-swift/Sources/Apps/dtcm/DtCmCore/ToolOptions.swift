import Foundation

/// What dtcm_insert, dtcm_delete and dtcm_lookup share (cm_args in the C
/// tools): the options, and the calendar they open. A calendar is a user
/// name ("ivan" or "ivan@host": the host part is ignored, there is no
/// server any more) or the path of an .ics file.
public struct ToolOptions {
    public var calendar: String?
    public var date: String?
    public var view: String?
    public var what: String?
    public var start: String?
    public var end: String?
    public var repeats: String?
    public var count: String?
    public var file: String?
    public var bad: String?

    /// -c calendar -d date -v view -w what -s start -e end -r repeat -f for
    /// -a file. -t is the old name of -c.
    public init(_ args: [String]) {
        var i = 0
        while i < args.count {
            let a = args[i]
            let value: String? = i + 1 < args.count ? args[i + 1] : nil
            switch a {
            case "-c", "-t": calendar = value
            case "-d": date = value
            case "-v": view = value
            case "-w": what = value
            case "-s": start = value
            case "-e": end = value
            case "-r": repeats = value
            case "-f": count = value
            case "-a": file = value
            default: bad = a; return
            }
            if value == nil { bad = a; return }
            i += 2
        }
    }

    /// The options of the tool that runs; it ends with its usage when they are wrong.
    public static func ofProgram(usage: String) -> ToolOptions {
        let options = ToolOptions(Array(CommandLine.arguments.dropFirst()))
        if options.bad != nil { fail("Usage:\n\t\(usage)\n") }
        return options
    }

    /// The store, or the end of the tool.
    public func requiredStore() -> CalendarStore {
        do { return try store() } catch { Self.fail("\nCould not open calendar \"\(calendar ?? Self.user())\"\n") }
    }

    private static func fail(_ text: String) -> Never {
        FileHandle.standardError.write(Data(text.utf8))
        exit(1)
    }

    public static func user() -> String {
        ProcessInfo.processInfo.environment["USER"] ?? ProcessInfo.processInfo.environment["LOGNAME"] ?? "user"
    }

    /// The store for -c, loaded (importing the old callog the first time).
    /// $HOME, as the C tools used it (NSHomeDirectory reads the password file).
    public static var home: String { ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory() }

    public func store(home: String = ToolOptions.home) throws -> CalendarStore {
        let target = calendar ?? ToolOptions.user()
        if target.hasSuffix(".ics") || target.contains("/") {
            let s = CalendarStore(path: target, name: (target as NSString).lastPathComponent)
            try s.load()
            return s
        }
        let user = String(target.split(separator: "@").first ?? Substring(target))
        let s = CalendarStore(path: CalendarStore.defaultPath(user: user, home: home), name: user)
        try s.load(importing: CalendarStore.callogPath(user: user), author: user)
        return s
    }
}
