import Dispatch
import DtSvcCore
import DtsessionX11
import Foundation

extension ColorServer {
    // MARK: - palettes (`GetPaletteDefinition`, `ReadPaletteFile`)

    private static var installTop: String {
        let environment = ProcessInfo.processInfo.environment
        if let top = environment["CDE_INSTALLATION_TOP"] { return top }
        if let own = executablePath(CommandLine.arguments.first ?? "dtsession-swift") {
            return URL(fileURLWithPath: own).resolvingSymlinksInPath()
                .deletingLastPathComponent().deletingLastPathComponent().path
        }
        return "/usr/dt"
    }

    static var systemPaletteDirectory: String { installTop + "/palettes" }
    static var configPaletteDirectory: String {
        (ProcessInfo.processInfo.environment["CDE_CONFIGURATION_TOP"] ?? "/etc/dt") + "/palettes"
    }

    static func contains(_ directory: String, _ file: String) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: directory))?.contains(file) ?? false
    }

    /// The last of: system or config directory, dtstyle.paletteDirectories,
    /// ~/.dt/palettes, that holds the palette; else the system Default.dp.
    func paletteDefinition(_ db: XResourceDatabase, screen: Int32, file: String) -> Palette? {
        var directory: String?
        if Self.contains(Self.systemPaletteDirectory, file) {
            directory = Self.systemPaletteDirectory
        } else if Self.contains(Self.configPaletteDirectory, file) {
            directory = Self.configPaletteDirectory
        }
        if let list = db.string("dtstyle.paletteDirectories", "Dtstyle.PaletteDirectories"),
           let found = list.split(whereSeparator: \.isWhitespace).map(String.init).first(where: { Self.contains($0, file) }) {
            directory = found
        }
        let user = userHomeDirectory().path + "/.dt/palettes"
        if Self.contains(user, file) { directory = user }
        if let directory, let palette = readPalette(screen: screen, directory: directory, file: file) {
            return palette
        }
        return readPalette(screen: screen, directory: Self.systemPaletteDirectory, file: Self.defaultColorPalette)
    }

    private func readPalette(screen number: Int32, directory: String, file: String) -> Palette? {
        let path = directory + "/" + file
        guard let handle = FileHandle(forReadingAtPath: path) else {
            print("error opening \(path)")
            return nil
        }
        defer { try? handle.close() }
        // The original reads one 1024 byte buffer and refuses more.
        let bytes = [UInt8](handle.readData(ofLength: 1024))
        guard !bytes.isEmpty, bytes.count < 1024 else {
            Self.warn("Color Server Warning, the size of file is invalid: \(directory).")
            return nil
        }
        let palette = Palette(name: Palette.baseName(file))
        guard parse(bytes, screen: screens[Int(number)], number: number, into: palette) else {
            Self.warn("Color Server Warning, invalid information in '\(directory)/\(file)'.")
            return nil
        }
        return palette
    }

    /// `ParsePaletteInfo`: one background per line up to "!" or the end;
    /// the other four colours are computed as Motif does.
    private func parse(_ bytes: [UInt8], screen: Screen, number: Int32, into palette: Palette) -> Bool {
        if screen.monitor != .blackWhite, ["WhiteBlack", "BlackWhite", "White", "Black"].contains(palette.name) {
            return false
        }
        let colormap = XDefaultColormap(display, number)
        var lines = bytes.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)[...]
        if bytes.last == UInt8(ascii: "\n") { lines = lines.dropLast() }
        for line in lines {
            if line.first == UInt8(ascii: "!") { break }
            var parsed = XColor()
            let spec = String(decoding: line, as: UTF8.self)
            guard XParseColor(display, colormap, spec, &parsed) != 0 else { return false }
            let bg = RGB(red: parsed.red, green: parsed.green, blue: parsed.blue)
            let derived = MotifColorCalculation.derive(from: bg)
            var set = ColorSet()
            set.bg = Self.xcolor(bg)
            set.fg = Self.xcolor(derived.foreground)
            set.sc = Self.xcolor(derived.select)
            set.ts = Self.xcolor(derived.topShadow)
            set.bs = Self.xcolor(derived.bottomShadow)
            if screen.monitor == .blackWhite {
                Self.initializeBlackWhite(&set, backgroundIsBlack: parsed.red == 0)
            } else {
                if screen.usePixmaps == 1 { // the computed shadows are not used
                    set.ts = Self.xcolor(.white)
                    set.bs = Self.xcolor(.black)
                }
                switch screen.foreground {
                case .black: set.fg = Self.xcolor(.black)
                case .white: set.fg = Self.xcolor(.white)
                case .dynamic: break
                }
            }
            palette.colors[palette.numberOfColors] = set
            palette.numberOfColors += 1
            if screen.monitor == .blackWhite && palette.numberOfColors == 2 { break }
            if (screen.monitor == .lowColor || screen.monitor == .mediumColor) && palette.numberOfColors == 4 { break }
            if palette.numberOfColors == Palette.maxColors { break }
        }
        if screen.monitor == .lowColor {
            palette.numberOfColors = 2
            palette.switchActiveInactiveToPrimarySecondary()
        }
        return true
    }

    static func xcolor(_ c: RGB) -> XColor {
        var x = XColor()
        x.red = c.red
        x.green = c.green
        x.blue = c.blue
        return x
    }

    /// `InitializeBW`.
    private static func initializeBlackWhite(_ set: inout ColorSet, backgroundIsBlack: Bool) {
        let on = xcolor(backgroundIsBlack ? .white : .black), off = xcolor(backgroundIsBlack ? .black : .white)
        set.fg = on
        set.ts = on
        set.bs = on
        set.sc = off
    }
}
