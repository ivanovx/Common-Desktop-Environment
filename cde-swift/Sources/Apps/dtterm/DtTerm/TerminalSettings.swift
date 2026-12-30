import DtTermSystem
import Foundation

/// The command line and the X resources, as values the terminal starts with.
struct TerminalSettings {
    let title: String
    let command: [String]
    let fontName: String
    let columns: Int, rows: Int
    let foreground: Int, background: Int
    let showsMenuBar: Bool, showsScrollbar: Bool
    let hasVisualBell: Bool
    /// Seconds between the phases of the cursor.
    let blinkInterval: Double
    let blinksCursor: Bool
    let applicationCursorKeys: Bool, applicationKeypad: Bool
    let autoWrap: Bool
    /// TERM for the programs. Few systems know "dtterm", and a shell that does
    /// not know its terminal breaks long lines wrongly.
    let terminalName: String
    let isLoginShell: Bool
    let scrollbackLimit: Int

    init(_ options: TerminalOptions, display: OpaquePointer) {
        let resources = Self.resources(display, overrides: options.resourceOverrides)
        title = options.title
        command = options.command
        fontName = options.font ?? resources.string(["term.font", "font", "fontList", "userFont"], default: "Monospace 11")

        let size = options.geometry?.split(whereSeparator: { $0 == "x" || $0 == "+" }).compactMap { Int($0) } ?? []
        columns = max(20, size.first ?? resources.integer(["columns"], default: 80))
        rows = max(5, size.dropFirst().first ?? resources.integer(["rows"], default: 24))

        let text = Self.color(options.foreground ?? resources.string(["term.foreground", "foreground"], default: "#cccccc"), fallback: 7)
        let paper = Self.color(options.background ?? resources.string(["term.background", "background"], default: "black"), fallback: 0)
        let isReversed = resources.boolean(["term.reverseVideo", "reverseVideo"], default: false)
        foreground = isReversed ? paper : text
        background = isReversed ? text : paper

        showsMenuBar = resources.boolean(["menuBar"], default: true)
        showsScrollbar = resources.boolean(["scrollBar", "scrollbar"], default: true)
        hasVisualBell = resources.boolean(["visualBell"], default: false)
        let blinkRate = max(0, resources.integer(["blinkRate"], default: 500))
        blinkInterval = Double(max(50, blinkRate)) / 1000
        blinksCursor = resources.boolean(["cursorBlink"], default: blinkRate > 0) && blinkRate > 0
        applicationCursorKeys = resources.boolean(["appCursorDefault", "applicationCursorKeys"], default: false)
        applicationKeypad = resources.boolean(["appKeypadDefault", "applicationKeypad"], default: false)
        autoWrap = resources.boolean(["autoWrap"], default: true)
        terminalName = resources.string(["termName"], default: "xterm-256color")
        isLoginShell = resources.boolean(["loginShell", "subprocessLoginShell"], default: false)
        scrollbackLimit = Self.scrollbackLimit(resources.string(["saveLines"], default: "4s"), rows: rows)
    }

    /// The later ones win.
    private static func resources(_ display: OpaquePointer, overrides: [String]) -> TerminalResources {
        let environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var resources = TerminalResources()
        resources.loadFile("/usr/dt/app-defaults/Dtterm")
        if let directory = environment["XAPPLRESDIR"] { resources.loadFile("\(directory)/Dtterm") }
        resources.loadFile("\(home)/.Xdefaults")
        resources.loadFile("\(home)/.Xresources")
        if let manager = XResourceManagerString(display) { resources.load(String(cString: manager)) }
        if let file = environment["XENVIRONMENT"] { resources.loadFile(file) }
        for override in overrides { resources.load(override) }
        return resources
    }

    /// `saveLines`: a number of lines, or with "s" of screens.
    private static func scrollbackLimit(_ value: String, rows: Int) -> Int {
        let number = Int(String(value.prefix { $0.isNumber || $0 == "-" })) ?? 4
        return min(1_000_000, max(0, value.lowercased().hasSuffix("s") ? (number + 1) * rows - rows : number))
    }

    private static func color(_ value: String, fallback: Int) -> Int {
        let names = ["black": 0x000000, "red": 0xcc0000, "green": 0x00aa00, "yellow": 0xaa8800,
                     "blue": 0x3366cc, "magenta": 0xaa44aa, "cyan": 0x00aaaa, "white": 0xffffff]
        if let rgb = names[value.lowercased()] { return 0x1000000 | rgb }
        let digits = value.hasPrefix("#") ? String(value.dropFirst()) : value
        guard digits.count == 6, let rgb = Int(digits, radix: 16) else { return fallback }
        return 0x1000000 | rgb
    }
}
