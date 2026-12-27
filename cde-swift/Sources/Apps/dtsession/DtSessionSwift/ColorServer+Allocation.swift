import Dispatch
import DtSvcCore
import DtsessionX11
import Foundation

extension ColorServer {
    // MARK: - colour cells (`AllocateColors`)

    func allocateColors() {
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
}
