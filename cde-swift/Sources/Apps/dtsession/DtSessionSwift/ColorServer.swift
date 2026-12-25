// The colour server of the session (dtsession SrvPalette.c, SrvFile_io.c).
// For every screen it reads the colour resources, loads the palette (.dp),
// allocates its colours and answers Motif clients asking for them through
// the "Customize Data:<screen>" selection. It also puts the palette name and
// the default background/foreground into RESOURCE_MANAGER.
//
// It keeps its own X connection for the whole session: the selections and
// the read/write colour cells live as long as that connection.
//
// Differences from C:
//  - a palette that cannot be read falls back to the system Default.dp
//    instead of switching the colour server off;
//  - a bad palette file is reported, not unlinked (the C code unlinked the
//    palette directory by mistake);
//  - dtstyle.paletteDirectories with several directories works (the C loop
//    never advanced past the first blank);
//  - messages go to stderr (the session log) instead of ~/.dt/errorlog.

import Dispatch
import DtSvcCore
import DtsessionX11
import Foundation

typealias RGB = MotifColorCalculation.RGB

enum MonitorType: Int32 {
    case blackWhite = 0, lowColor, mediumColor, highColor
    /// The "DEFAULT" resource value, resolved by the number of planes.
    static let unset: Int32 = 4
}

enum ForegroundUse: Int32 { case dynamic = 0, black, white }

struct ColorSet {
    var fg = XColor(), bg = XColor(), ts = XColor(), bs = XColor(), sc = XColor()
}

final class Palette {
    static let suffix = ".dp"
    static let maxColors = 8

    let name: String
    var numberOfColors = 0
    var colors = [ColorSet](repeating: ColorSet(), count: maxColors)
    /// The pixel set string, built once (`converted`).
    var converted: [UInt8]?

    init(name: String) { self.name = name }

    /// "Default.dp" -> "Default".
    static func baseName(_ file: String) -> String {
        file.hasSuffix(suffix) ? String(file.dropLast(suffix.count)) : file
    }

    /// `SwitchAItoPS`: low colour uses entries 3 and 2 as 0 and 1.
    func switchActiveInactiveToPrimarySecondary() {
        colors[0] = colors[3]
        colors[1] = colors[2]
    }
}

/// Resources of one screen (`Appdata`), as XtGetSubresources gives them.
struct ColorResources {
    var colorUse = MonitorType.unset
    var shadowPixmaps: Int32 = -1
    var foreground = ForegroundUse.dynamic
    var dynamicColor = true
    var writeXrdbColors = true
    var colorPalette = "DEFAULT"
    var monochromePalette = "Black.dp"

    init(_ db: XResourceDatabase, screen: Int32) {
        func value(_ name: String, _ className: String) -> String? {
            db.string("dtsession.\(screen).\(name)", "ColorServer.\(screen).\(className)")
        }
        func warn(_ text: String, _ type: String) {
            fputs("dtsession-swift: Cannot convert string \"\(text)\" to type \(type)\n", stderr)
        }
        if let text = value("colorUse", "ColorUse") {
            switch text.lowercased() {
            case "high_color": colorUse = MonitorType.highColor.rawValue
            case "medium_color": colorUse = MonitorType.mediumColor.rawValue
            case "low_color": colorUse = MonitorType.lowColor.rawValue
            case "b_w": colorUse = MonitorType.blackWhite.rawValue
            case "default": colorUse = MonitorType.unset
            default: warn(text, "ColorUse")
            }
        }
        if let text = value("shadowPixmaps", "ShadowPixmaps") {
            switch text.lowercased() {
            case "true": shadowPixmaps = 1
            case "false": shadowPixmaps = 0
            case "default": shadowPixmaps = -1
            default: warn(text, "ShadowPixmaps")
            }
        }
        if let text = value("foregroundColor", "ForegroundColor") {
            switch text.lowercased() {
            case "dynamic": foreground = .dynamic
            case "black": foreground = .black
            case "white": foreground = .white
            default: warn(text, "ForegroundColor")
            }
        }
        if let text = value("dynamicColor", "DynamicColor") {
            if let b = XResourceDatabase.boolean(text) { dynamicColor = b } else { warn(text, "Boolean") }
        }
        if let text = value("writeXrdbColors", "WriteXrdbColors") {
            if let b = XResourceDatabase.boolean(text) { writeXrdbColors = b } else { warn(text, "Boolean") }
        }
        if let text = value("colorPalette", "ColorPalette") { colorPalette = text }
        if let text = value("monochromePalette", "MonochromePalette") { monochromePalette = text }
    }
}

final class ColorServer {
    static let maxScreens = 6
    private static let defaultColorPalette = "Default.dp"
    private static let defaultGrayPalette = "GrayScale.dp"
    private static let doRGB: CChar = 7 // DoRed | DoGreen | DoBlue
    private static let xaString = Atom(31)

    /// Per screen state (`ColorSrv`).
    struct Screen {
        var monitor = MonitorType.mediumColor
        var foreground = ForegroundUse.dynamic
        /// 1, 0, or -1 when left to "DEFAULT" on 5 planes: C treats -1 as
        /// "pixmaps" in some places and not in others; kept as it is.
        var usePixmaps: Int32 = 0
        var dynamicColor = true
        var customize = Atom(0)
        var window = Window(0)
        var palette: Palette!

        var pixmapsOn: Bool { usePixmaps != 0 }
    }

    private let display: OpaquePointer
    private var screens: [Screen] = []
    private var pixelSetAtom = Atom(0)
    private var typeOfMonitorAtom = Atom(0)
    private var pixelSetPropertyAtom = Atom(0)
    private var writeXrdbColors = true
    private let queue = DispatchQueue(label: "dtsession-swift.colorserver")
    private var source: DispatchSourceRead?

    private init(display: OpaquePointer) { self.display = display }

    /// `InitializeDtcolor`: nil when the colour server could not start.
    static func start(displayName: String) -> ColorServer? {
        guard let display = XOpenDisplay(displayName) else {
            fputs("dtsession-swift: colour server: cannot open display \(displayName)\n", stderr)
            return nil
        }
        let server = ColorServer(display: display)
        guard server.checkMonitor() else {
            for screen in server.screens where screen.customize != 0 {
                XSetSelectionOwner(display, screen.customize, 0, 0)
            }
            XCloseDisplay(display)
            return nil
        }
        server.allocateColors()
        if server.writeXrdbColors {
            addToResourceManager(display, server.defaultColorsResource())
            server.cacheProperties()
        }
        XFlush(display)
        server.listen()
        return server
    }

    func close() {
        queue.sync {
            source?.cancel()
            source = nil
            XCloseDisplay(display)
        }
    }

    private static func warn(_ text: String) { fputs("ColorServer: \(text)\n", stderr) }

    // MARK: - screens (`CheckMonitor`, `SetDefaults`)

    private func checkMonitor() -> Bool {
        let count = min(Int(XScreenCount(display)), Self.maxScreens)
        pixelSetAtom = XInternAtom(display, "Pixel Sets", 0)
        typeOfMonitorAtom = XInternAtom(display, "Type Of Monitor", 0)
        pixelSetPropertyAtom = XInternAtom(display, "SDT Pixel Set", 0)
        let db = XResourceDatabase(display: display)
        for number in 0..<Int32(count) {
            var screen = Screen()
            let root = XRootWindow(display, number)
            let black = XBlackPixel(display, number)
            screen.window = XCreateSimpleWindow(display, root, 0, 0, 1, 1, 0, black, black)
            screen.customize = XInternAtom(display, "Customize Data:\(number)", 0)
            screens.append(screen)
            XSetSelectionOwner(display, screen.customize, screen.window, 0)
            guard XGetSelectionOwner(display, screen.customize) == screen.window else {
                Self.warn("Color Server Warning: couldn't get ownership of the selection:  colorSrv.XA_CUSTOMIZE[\(number)].")
                return false
            }
            var resources = ColorResources(db, screen: number)
            setDefaults(&screens[Int(number)], number, &resources)
            writeXrdbColors = resources.writeXrdbColors

            let palette: Palette?
            if screens[Int(number)].monitor != .blackWhite {
                palette = paletteDefinition(db, screen: number, file: resources.colorPalette)
            } else {
                let mono = Palette(name: Palette.baseName(resources.monochromePalette))
                mono.numberOfColors = 2
                palette = mono
            }
            guard let palette else { return false }
            screens[Int(number)].palette = palette
            let kind = screens[0].monitor == .blackWhite ? "MonochromePalette" : "ColorPalette"
            addToResourceManager(display, "*\(number)*\(kind): \(palette.name)\(Palette.suffix)\n")
        }
        return true
    }

    private func setDefaults(_ screen: inout Screen, _ number: Int32, _ r: inout ColorResources) {
        screen.usePixmaps = r.shadowPixmaps
        screen.dynamicColor = r.dynamicColor
        let visualClass = XDefaultVisual(display, number).pointee.`class`
        // Only GrayScale and PseudoColor colours can change on the fly.
        if visualClass != GrayScale && visualClass != PseudoColor { screen.dynamicColor = false }
        if r.colorPalette == "DEFAULT" {
            r.colorPalette = visualClass == GrayScale || visualClass == StaticGray
                ? Self.defaultGrayPalette : Self.defaultColorPalette
        }
        let use = MonitorType(rawValue: r.colorUse)
        func blackWhite() { screen.monitor = .blackWhite; screen.dynamicColor = false }
        switch XDisplayPlanes(display, number) {
        case ..<3:
            blackWhite()
        case 3:
            if use == .lowColor { screen.monitor = .lowColor } else { blackWhite() }
            screen.usePixmaps = 1
        case 4:
            switch use {
            case .mediumColor:
                r.shadowPixmaps = -1
                screen.monitor = .mediumColor
            case .blackWhite: blackWhite()
            default: screen.monitor = .lowColor
            }
            if r.shadowPixmaps == -1 { screen.usePixmaps = 1 }
        case 5:
            switch use {
            case .highColor:
                r.shadowPixmaps = -1
                screen.monitor = .highColor
            case .mediumColor: screen.monitor = .mediumColor
            case .blackWhite: blackWhite()
            default: screen.monitor = .lowColor
            }
        default:
            switch use {
            case .highColor: screen.monitor = .highColor
            case .lowColor: screen.monitor = .lowColor
            case .blackWhite: blackWhite()
            default: screen.monitor = .mediumColor
            }
            if r.shadowPixmaps == -1 { screen.usePixmaps = 0 }
        }
        screen.foreground = r.foreground
    }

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

    private static func contains(_ directory: String, _ file: String) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: directory))?.contains(file) ?? false
    }

    /// The last of: system or config directory, dtstyle.paletteDirectories,
    /// ~/.dt/palettes, that holds the palette; else the system Default.dp.
    private func paletteDefinition(_ db: XResourceDatabase, screen: Int32, file: String) -> Palette? {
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

    private static func xcolor(_ c: RGB) -> XColor {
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

    // MARK: - colour cells (`AllocateColors`)

    private func allocateColors() {
        for number in screens.indices {
            let pixels = numberOfPixels(number)
            if pixels != 0 {
                if screens[number].dynamicColor {
                    if !allocateReadWrite(number, pixels) { return }
                } else {
                    allocateReadOnly(number)
                }
            }
            if screens[number].monitor == .blackWhite { setBlackWhite(number) }
            XSync(display, 0)
        }
    }

    /// `GetNumOfPixels`.
    private func numberOfPixels(_ number: Int) -> Int {
        let screen = screens[number]
        guard screen.monitor != .blackWhite else { return 0 }
        let perColor: Int
        if screen.usePixmaps == 0 {
            perColor = screen.foreground == .dynamic ? 5 : 4
        } else {
            perColor = screen.foreground == .dynamic ? 3 : 2
        }
        return screen.palette.numberOfColors * perColor
    }

    private func setBlackWhite(_ number: Int) {
        let screen = Int32(number)
        func black() -> XColor {
            var c = Self.xcolor(.black); c.pixel = XBlackPixel(display, screen); return c
        }
        func white() -> XColor {
            var c = Self.xcolor(.white); c.pixel = XWhitePixel(display, screen); return c
        }
        func set(_ light: Bool) -> ColorSet {
            // A light set: white background, black text and shadows.
            let paper = light ? white() : black(), ink = light ? black() : white()
            return ColorSet(fg: ink, bg: paper, ts: ink, bs: ink, sc: paper)
        }
        let palette = screens[number].palette!
        // color[0] is secondary, color[1] primary.
        switch palette.name {
        case "WhiteBlack": palette.colors[0] = set(true); palette.colors[1] = set(false)
        case "BlackWhite": palette.colors[0] = set(false); palette.colors[1] = set(true)
        case "White": palette.colors[0] = set(true); palette.colors[1] = set(true)
        default: palette.colors[0] = set(false); palette.colors[1] = set(false)
        }
    }

    /// `AllocReadWrite`: on failure, settles for what the colormap still has
    /// (`FindMaximumDefault`).
    private func allocateReadWrite(_ number: Int, _ wanted: Int) -> Bool {
        let colormap = XDefaultColormap(display, Int32(number))
        var planeMask: UInt = 0
        var pixels = [UInt](repeating: 0, count: wanted)
        if XAllocColorCells(display, colormap, 0, &planeMask, 0, &pixels, UInt32(wanted)) == 0 {
            let available = maximumDefault(number)
            if available == 0 {
                Self.warn("Warning, found more pixels then are available.\(number)")
                return false
            }
            if screens[number].monitor == .blackWhite { return true }
            pixels = [UInt](repeating: 0, count: available)
            if XAllocColorCells(display, colormap, 0, &planeMask, 0, &pixels, UInt32(available)) == 0 {
                Self.warn("Warning, can't allocate enough pixels.")
                return false
            }
        }
        if screens[number].monitor != .blackWhite { matchAndStore(number, pixels) }
        return true
    }

    /// `MatchAndStore`: bg, sc, [ts, bs], [fg] per colour, then XStoreColors.
    private func matchAndStore(_ number: Int, _ pixels: [UInt]) {
        let screen = screens[number], palette = screen.palette!, s = Int32(number)
        var stored: [XColor] = []
        var next = 0
        func take(_ color: inout XColor) {
            color.pixel = pixels[next]
            color.flags = Self.doRGB
            stored.append(color)
            next += 1
        }
        for i in 0..<palette.numberOfColors {
            take(&palette.colors[i].bg)
            take(&palette.colors[i].sc)
            if screen.usePixmaps == 0 {
                take(&palette.colors[i].ts)
                take(&palette.colors[i].bs)
            } else {
                palette.colors[i].ts.pixel = XWhitePixel(display, s)
                palette.colors[i].ts.flags = 0
                palette.colors[i].bs.pixel = XBlackPixel(display, s)
                palette.colors[i].bs.flags = 0
            }
            switch screen.foreground {
            case .dynamic: take(&palette.colors[i].fg)
            case .black: palette.colors[i].fg.pixel = XBlackPixel(display, s); palette.colors[i].fg.flags = 0
            case .white: palette.colors[i].fg.pixel = XWhitePixel(display, s); palette.colors[i].fg.flags = 0
            }
        }
        if !stored.isEmpty {
            XStoreColors(display, XDefaultColormap(display, s), &stored, Int32(stored.count))
        }
    }

    /// `AllocReadOnly`: the nearest colours; never fails.
    private func allocateReadOnly(_ number: Int) {
        let screen = screens[number], palette = screen.palette!, s = Int32(number)
        let colormap = XDefaultColormap(display, s)
        for i in 0..<palette.numberOfColors {
            XAllocColor(display, colormap, &palette.colors[i].bg)
            XAllocColor(display, colormap, &palette.colors[i].sc)
            if screen.usePixmaps == 0 {
                XAllocColor(display, colormap, &palette.colors[i].ts)
                XAllocColor(display, colormap, &palette.colors[i].bs)
            } else {
                palette.colors[i].ts.pixel = XWhitePixel(display, s)
                palette.colors[i].bs.pixel = XBlackPixel(display, s)
            }
            switch screen.foreground {
            case .dynamic: XAllocColor(display, colormap, &palette.colors[i].fg)
            case .black: palette.colors[i].fg.pixel = XBlackPixel(display, s)
            case .white: palette.colors[i].fg.pixel = XWhitePixel(display, s)
            }
        }
    }

    /// `FindMaximumDefault`: the richest setting that still fits.
    private func maximumDefault(_ number: Int) -> Int {
        let left = freeCells(number)
        if left < 4 {
            screens[number].monitor = .blackWhite
            return 1
        }
        func use(_ pixmaps: Int32, _ fg: ForegroundUse, _ n: Int) -> Int {
            screens[number].usePixmaps = pixmaps
            screens[number].foreground = fg
            return n
        }
        switch screens[number].monitor {
        case .highColor where left >= 40, .mediumColor where left >= 20, .lowColor where left >= 10:
            return 0
        default: break
        }
        if screens[number].monitor == .highColor {
            if left >= 32 { return use(0, .white, 32) }
            if left >= 24 { return use(1, .dynamic, 24) }
            if left >= 16 { return use(1, .white, 16) }
            screens[number].monitor = .mediumColor
            screens[number].palette.numberOfColors = 4
        }
        if screens[number].monitor == .mediumColor {
            if left >= 16 { return use(0, .white, 16) }
            if left >= 12 { return use(1, .dynamic, 12) }
            if left >= 8 { return use(1, .white, 8) }
            screens[number].monitor = .lowColor
            screens[number].palette.numberOfColors = 2
            screens[number].palette.switchActiveInactiveToPrimarySecondary()
        }
        if screens[number].monitor == .lowColor {
            if left >= 10 { return use(0, .dynamic, 10) }
            if left >= 8 { return use(0, .white, 8) }
            if left >= 6 { return use(1, .dynamic, 6) }
            if left >= 4 { return use(1, .white, 4) }
        }
        return 0
    }

    /// `FindNumOfPixels`: binary search for the free cells of the colormap.
    private func freeCells(_ number: Int) -> Int {
        let s = Int32(number)
        let colormap = XDefaultColormap(display, s)
        let total = Int(XDisplayCells(display, s))
        var pixels = [UInt](repeating: 0, count: max(total, 1))
        var planeMask: UInt = 0
        func tryAllocate(_ n: Int) -> Bool {
            guard XAllocColorCells(display, colormap, 0, &planeMask, 0, &pixels, UInt32(n)) != 0 else { return false }
            XFreeColors(display, colormap, &pixels, Int32(n), 0)
            return true
        }
        var count = total, countdown = total, base = 0
        for _ in 0..<Int(XDisplayPlanes(display, s)) {
            countdown /= 2
            if !tryAllocate(count) {
                count = base + countdown
            } else if count != total {
                base = count
                count = base + countdown
            }
        }
        if !tryAllocate(count) { count -= 1 }
        return count
    }

    // MARK: - what clients read

    /// "*background"/"*foreground" from the default primary colour set.
    private func defaultColorsResource() -> String {
        let screen = screens[0]
        if screen.monitor != .blackWhite {
            let set = screen.palette.colors[screen.monitor == .highColor ? 4 : 1]
            func hex(_ c: XColor) -> String { String(format: "#%04X%04X%04X", c.red, c.green, c.blue) }
            return "*background: \(hex(set.bg))\n*foreground: \(hex(set.fg))\n"
        }
        if ["WhiteBlack", "Black"].contains(screen.palette.name) {
            return "*background: #000000000000\n*foreground: #FFFFFFFFFFFF\n"
        }
        return "*background: #FFFFFFFFFFFF\n*foreground: #000000000000\n"
    }

    /// `convert_pixel_set`: "<monitor>_" then bg_fg_ts_bs_sc_ for 8 sets.
    private func pixelSet(_ number: Int) -> [UInt8] {
        let screen = screens[number]
        if let converted = screen.palette.converted { return converted }
        let mapping: [Int]
        switch screen.monitor {
        case .highColor: mapping = [0, 1, 2, 3, 4, 5, 6, 7]
        case .mediumColor: mapping = [0, 1, 2, 3, 1, 1, 2, 1]
        case .lowColor, .blackWhite: mapping = [0, 1, 1, 1, 1, 1, 1, 1]
        }
        var text = String(screen.monitor.rawValue, radix: 16) + "_"
        for index in mapping {
            let c = screen.palette.colors[index]
            for pixel in [c.bg.pixel, c.fg.pixel, c.ts.pixel, c.bs.pixel, c.sc.pixel] {
                text += String(pixel, radix: 16) + "_"
            }
        }
        let bytes = Array(text.utf8)
        screen.palette.converted = bytes
        return bytes
    }

    /// `_DtCacheProperties`: the pixel set of screen 0 with the version
    /// character, on the screen 0 window. As in C, the cached string keeps
    /// the version character from then on.
    private func cacheProperties() {
        let palette = screens[0].palette!
        var bytes = pixelSet(0)
        bytes.append(UInt8(ascii: "1")) // XmPIXEL_SET_PROP_VERSION
        palette.converted = bytes
        bytes.withUnsafeBufferPointer {
            _ = XChangeProperty(display, screens[0].window, pixelSetPropertyAtom, Self.xaString, 8,
                                PropModeAppend, $0.baseAddress, Int32($0.count))
        }
    }

    /// `convert_selection`.
    private func reply(selection: Atom, target: Atom) -> [UInt8]? {
        let number = screens.firstIndex { $0.customize == selection } ?? 0
        let screen = screens[number]
        if target == pixelSetAtom { return pixelSet(number) }
        if target == typeOfMonitorAtom {
            let fields = [screen.monitor.rawValue, screen.usePixmaps, screen.foreground.rawValue, screen.dynamicColor ? 1 : 0]
            return Array(fields.map { String(UInt32(bitPattern: $0), radix: 16) }.joined(separator: "_").utf8)
        }
        return nil
    }

    // MARK: - events

    private func listen() {
        let source = DispatchSource.makeReadSource(fileDescriptor: XConnectionNumber(display), queue: queue)
        source.setEventHandler { [weak self] in self?.drainEvents() }
        self.source = source
        source.resume()
        queue.async { [weak self] in self?.drainEvents() }
    }

    private func drainEvents() {
        while XPending(display) > 0 {
            var event = XEvent()
            XNextEvent(display, &event)
            switch event.type {
            case SelectionRequest: answer(event.xselectionrequest)
            case SelectionClear: lost(event.xselectionclear.selection)
            default: break
            }
        }
        XFlush(display)
    }

    private func answer(_ request: XSelectionRequestEvent) {
        let property = request.property == 0 ? request.target : request.property
        var notify = XSelectionEvent()
        notify.type = SelectionNotify
        notify.display = display
        notify.requestor = request.requestor
        notify.selection = request.selection
        notify.target = request.target
        notify.time = request.time
        notify.property = 0
        if let data = reply(selection: request.selection, target: request.target) {
            data.withUnsafeBufferPointer {
                _ = XChangeProperty(display, request.requestor, property, Self.xaString, 8, PropModeReplace,
                                    $0.baseAddress, Int32($0.count))
            }
            notify.property = property
        }
        var event = XEvent()
        event.xselection = notify
        XSendEvent(display, request.requestor, 0, 0, &event)
    }

    /// `lose_selection`: should never happen.
    private func lost(_ selection: Atom) {
        XDeleteProperty(display, screens[0].window, pixelSetPropertyAtom)
        var name = "(null)"
        if let text = XGetAtomName(display, selection) {
            name = String(cString: text)
            XFree(text)
        }
        Self.warn("Color Server Warning, losing ownership of the selection:  \(name)\nShould never lose the selection.")
    }
}
