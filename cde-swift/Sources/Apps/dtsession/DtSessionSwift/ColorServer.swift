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

final class ColorServer {
    static let maxScreens = 6
    static let defaultColorPalette = "Default.dp"
    private static let defaultGrayPalette = "GrayScale.dp"
    static let doRGB: CChar = 7 // DoRed | DoGreen | DoBlue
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

    let display: OpaquePointer
    var screens: [Screen] = []
    private var pixelSetAtom = Atom(0)
    private var typeOfMonitorAtom = Atom(0)
    private var pixelSetPropertyAtom = Atom(0)
    var writeXrdbColors = true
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

    static func warn(_ text: String) { fputs("ColorServer: \(text)\n", stderr) }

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
