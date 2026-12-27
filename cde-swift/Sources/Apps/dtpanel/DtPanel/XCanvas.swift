import CCairo
import CX11
import MotifX11
import DtPanelCore
import Foundation
import MotifGraphics

/// Тънка обвивка около Xlib: цветове, 3D рамки, текст, изображения.
/// Рисува в Pixmap (двоен буфер) и го копира в прозореца при Expose.
///
/// Всички координати са логически; `px` ги прави пиксели на екрана.
final class XCanvas {
    let display: OpaquePointer
    let screen: Int32
    let root: Window
    let visual: UnsafeMutablePointer<Visual>
    let depth: Int32
    let colormap: Colormap
    private var atoms: [String: Atom] = [:]
    private var colorCache: [RGB: UInt] = [:]
    private var allocatedColorPixels: [UInt] = []
    private var font: UnsafeMutablePointer<XFontStruct>?
    private var isClosed = false

    private(set) var window: Window = 0
    private(set) var gc: GC?
    private(set) var backing: Pixmap = 0
    private(set) var width = 1
    private(set) var height = 1
    /// Cairo surface over `backing`, recreated when the buffer is replaced.
    private var cairoSurface: OpaquePointer?
    /// Drawing is limited to these rectangles.
    private var clip: [PixelRect]?

    init?(display: OpaquePointer) {
        self.display = display
        DisplayScale.configure(display)
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        guard let v = XDefaultVisual(display, screen) else { return nil }
        visual = v
        depth = XDefaultDepth(display, screen)
        colormap = XDefaultColormap(display, screen)
        for name in ["-*-helvetica-medium-r-normal-*-10-*-*-*-*-*-iso8859-1",
                     "-*-helvetica-medium-r-normal-*-12-*-*-*-*-*-iso8859-1",
                     "-*-*-medium-r-normal-*-12-*-*-*-*-*-*-*", "fixed", "6x13"] {
            if let f = XLoadQueryFont(display, Self.scaledFont(name)) { font = f; break }
        }
    }

    deinit { close() }

    /// Releases the X resources held by this canvas. The X window itself is
    /// owned by PanelApp and is destroyed there before the canvas is closed.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        releaseCairo()
        if let gc { XFreeGC(display, gc); self.gc = nil }
        if backing != 0 { XFreePixmap(display, backing); backing = 0 }
        if let font { XFreeFont(display, font); self.font = nil }
        if !allocatedColorPixels.isEmpty {
            var pixels = allocatedColorPixels
            pixels.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                XFreeColors(display, colormap, base, Int32(buffer.count), 0)
            }
            allocatedColorPixels.removeAll(keepingCapacity: false)
        }
        colorCache.removeAll(keepingCapacity: false)
    }

    /// Xlib keeps the size from the start of the connection; a resolution
    /// change is reported by the root window and recorded here.
    private(set) lazy var screenWidth = DisplayScale.screenWidth(display, screen)
    private(set) lazy var screenHeight = DisplayScale.screenHeight(display, screen)

    /// Returns whether the size really changed.
    func screenResized(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0, width != screenWidth || height != screenHeight else { return false }
        screenWidth = width
        screenHeight = height
        return true
    }
    var fontHeight: Int { font.map { Self.logicalUp($0.pointee.ascent + $0.pointee.descent) } ?? 12 }

    @inline(__always) private func px(_ value: Int) -> Int32 { Int32(DisplayScale.physical(value)) }
    @inline(__always) private func size(_ value: Int) -> UInt32 { UInt32(DisplayScale.physical(value)) }

    /// Мярка на сървъра в логически пиксели, нагоре: текстът винаги се побира.
    private static func logicalUp(_ value: Int32) -> Int { (Int(value) + DisplayScale.factor - 1) / DisplayScale.factor }

    /// Името с пикселния размер за мащаба на екрана.
    private static func scaledFont(_ name: String) -> String {
        guard DisplayScale.factor > 1 else { return name }
        if !name.hasPrefix("-") { return name == "fixed" ? "10x20" : name }
        var fields = name.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard fields.count > 7, let pixels = Int(fields[7]) else { return name }
        fields[7] = String(DisplayScale.physical(pixels))
        return fields.joined(separator: "-")
    }

    // MARK: Прозорци

    /// Създава прозорец, който се показва след `map()`; `overrideRedirect` го изважда от управлението на WM.
    func makeWindow(x: Int, y: Int, width w: Int, height h: Int, overrideRedirect: Bool,
                    eventMask: Int) -> Window {
        let win = XCreateSimpleWindow(display, root, px(x), px(y), size(max(w, 1)), size(max(h, 1)),
                                      0, 0, pixel(Palette.background))
        guard win != 0 else { return 0 }
        if overrideRedirect {
            var attrs = XSetWindowAttributes()
            attrs.override_redirect = 1
            XChangeWindowAttributes(display, win, XConst.cwOverrideRedirect, &attrs)
        }
        XSelectInput(display, win, eventMask)
        return win
    }

    /// Свързва този canvas с даден прозорец (създава GC и буфер).
    func attach(window win: Window, width w: Int, height h: Int) {
        guard !isClosed, win != 0, let createdGC = XCreateGC(display, win, 0, nil) else { return }
        window = win
        gc = createdGC
        if let f = font, let gc = gc { XSetFont(display, gc, f.pointee.fid) }
        resizeBuffer(width: w, height: h)
    }

    func resizeBuffer(width w: Int, height h: Int) {
        guard !isClosed, window != 0 else { return }
        let newWidth = max(w, 1)
        let newHeight = max(h, 1)
        let replacement = XCreatePixmap(display, window, size(newWidth), size(newHeight), UInt32(depth))
        guard replacement != 0 else { return }
        releaseCairo()
        if backing != 0 { XFreePixmap(display, backing) }
        backing = replacement
        width = newWidth
        height = newHeight
    }

    /// Draws with Cairo into the back buffer, between the Xlib primitives.
    /// The shared Motif painters (Launch button, LCD clock) use this, so
    /// the panel matches dtwm's built-in one pixel for pixel.
    func withCairo(_ body: (OpaquePointer) -> Void) {
        guard !isClosed, backing != 0 else { return }
        if cairoSurface == nil {
            cairoSurface = cairo_xlib_surface_create(display, backing, visual, px(width), px(height))
            if let cairoSurface {
                cairo_surface_set_device_scale(cairoSurface, Double(DisplayScale.factor), Double(DisplayScale.factor))
            }
        }
        guard let surface = cairoSurface, let context = cairo_create(surface) else { return }
        if let clip { CairoDrawing.clip(context, to: clip) }
        body(context)
        cairo_destroy(context)
        cairo_surface_flush(surface)
    }

    private func releaseCairo() {
        if let cairoSurface {
            cairo_surface_finish(cairoSurface)
            cairo_surface_destroy(cairoSurface)
        }
        cairoSurface = nil
    }

    /// Runs `body` with all drawing, by Xlib and by Cairo, kept inside `rects`.
    func clipped(to rects: [PixelRect], _ body: () -> Void) {
        guard let gc else { return }
        var area = rects.map {
            XRectangle(x: Int16(clamping: px($0.x)), y: Int16(clamping: px($0.y)),
                       width: UInt16(clamping: size($0.width)), height: UInt16(clamping: size($0.height)))
        }
        XSetClipRectangles(display, gc, 0, 0, &area, Int32(area.count), 0 /* Unsorted */)
        clip = rects
        body()
        clip = nil
        XSetClipMask(display, gc, 0)
    }

    /// Copies `rects` of the back buffer to the window.
    func present(_ rects: [PixelRect]) {
        guard let gc = gc, backing != 0 else { return }
        for rect in rects {
            XCopyArea(display, backing, window, gc, px(rect.x), px(rect.y), size(rect.width), size(rect.height), px(rect.x), px(rect.y))
        }
        XFlush(display)
    }

    // MARK: Цветове

    func pixel(_ c: RGB) -> UInt {
        if let p = colorCache[c] { return p }
        var xc = XColor()
        xc.red = UInt16(c.r * 257)
        xc.green = UInt16(c.g * 257)
        xc.blue = UInt16(c.b * 257)
        xc.flags = 7 // DoRed | DoGreen | DoBlue
        guard XAllocColor(display, colormap, &xc) != 0 else {
            let fallback = UInt(XBlackPixel(display, screen))
            colorCache[c] = fallback
            return fallback
        }
        colorCache[c] = xc.pixel
        allocatedColorPixels.append(xc.pixel)
        return xc.pixel
    }

    private func setFG(_ c: RGB) {
        if let gc = gc { XSetForeground(display, gc, pixel(c)) }
    }

    // MARK: Примитиви

    func fill(_ r: Rect, _ c: RGB) {
        guard let gc = gc, backing != 0, r.width > 0, r.height > 0 else { return }
        setFG(c)
        XFillRectangle(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height))
    }

    func verticalGradient(_ r: Rect, top: RGB, middle: RGB? = nil, bottom: RGB) {
        guard r.height > 0 else { return }
        let mid = middle ?? top
        for row in 0..<r.height {
            let t = Double(row) / Double(max(r.height - 1, 1))
            let a = t < 0.5 ? top : mid
            let b = t < 0.5 ? mid : bottom
            let local = t < 0.5 ? t * 2 : (t - 0.5) * 2
            func channel(_ shift: UInt32) -> UInt32 {
                let av = Double((a.value >> shift) & 0xFF), bv = Double((b.value >> shift) & 0xFF)
                return UInt32(av + (bv - av) * local)
            }
            let color = RGB(channel(16) << 16 | channel(8) << 8 | channel(0))
            fill(Rect(x: r.x, y: r.y + row, width: r.width, height: 1), color)
        }
    }

    func line(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int, _ c: RGB) {
        guard let gc = gc, backing != 0 else { return }
        setFG(c)
        if DisplayScale.factor > 1, x1 == x2 || y1 == y2 {
            // Цели логически пиксели, както в мащаб 1.
            XFillRectangle(display, backing, gc, px(min(x1, x2)), px(min(y1, y2)), size(abs(x2 - x1) + 1), size(abs(y2 - y1) + 1))
        } else {
            XDrawLine(display, backing, gc, px(x1), px(y1), px(x2), px(y2))
        }
    }

    func ellipse(_ r: Rect, fill filled: Bool, _ c: RGB) {
        guard let gc = gc, backing != 0 else { return }
        setFG(c)
        if filled {
            XFillArc(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height), 0, 360 * 64)
        } else {
            XDrawArc(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height), 0, 360 * 64)
        }
    }

    func triangle(_ p: [(Int, Int)], _ c: RGB) {
        guard let gc = gc, backing != 0, p.count == 3 else { return }
        setFG(c)
        var pts = p.map { XPoint(x: Int16(px($0.0)), y: Int16(px($0.1))) }
        XFillPolygon(display, backing, gc, &pts, 3, XConst.convex, XConst.coordModeOrigin)
    }

    /// CDE „shadow“ рамка: издигната (raised) или вдлъбната (sunken).
    func bevel(_ r: Rect, base: RGB, raised: Bool, thickness: Int = 2) {
        let hi = raised ? base.lighter : base.darker
        let lo = raised ? base.darker : base.lighter
        for i in 0..<thickness {
            line(r.x + i, r.y + i, r.maxX - 1 - i, r.y + i, hi)
            line(r.x + i, r.y + i, r.x + i, r.maxY - 1 - i, hi)
            line(r.x + i, r.maxY - 1 - i, r.maxX - 1 - i, r.maxY - 1 - i, lo)
            line(r.maxX - 1 - i, r.y + i, r.maxX - 1 - i, r.maxY - 1 - i, lo)
        }
    }

    // MARK: Текст

    func textWidth(_ s: String) -> Int {
        guard let f = font, !s.isEmpty else { return 0 }
        return Self.logicalUp(XTextWidth(f, s, Int32(s.utf8.count)))
    }

    /// `y` е базовата линия.
    func text(_ s: String, x: Int, baseline y: Int, _ c: RGB) {
        guard let gc = gc, backing != 0, font != nil, !s.isEmpty else { return }
        setFG(c)
        XDrawString(display, backing, gc, px(x), px(y), s, Int32(s.utf8.count))
    }

    func centeredText(_ s: String, in r: Rect, _ c: RGB) {
        let w = textWidth(s)
        text(s, x: r.x + max(0, (r.width - w) / 2), baseline: r.y + (r.height + fontHeight) / 2 - 2, c)
    }

    // MARK: Изображения

    /// Рисува иконата върху вече нарисуваното (прозрачността се запазва).
    func draw(_ image: IconSurface, at x: Int, _ y: Int) {
        withCairo { context in
            cairo_set_source_surface(context, image.surface, Double(x), Double(y))
            cairo_paint(context)
        }
    }

    // MARK: Свойства / съобщения

    func atom(_ name: String) -> Atom {
        if let atom = atoms[name] { return atom }
        let atom = XInternAtom(display, name, 0)
        atoms[name] = atom
        return atom
    }

    func atomName(_ value: Atom) -> String? {
        guard let name = XGetAtomName(display, value) else { return nil }
        defer { XFree(name) }
        return String(cString: name)
    }

    func setCdeWorkspaceHints(_ win: Window) {
        var values = [1, 1, 1, 0]
        let property = atom("_DT_WORKSPACE_HINTS")
        let count = Int32(values.count)
        values.withUnsafeMutableBytes { raw in
            _ = XChangeProperty(display, win, property, property, 32, XConst.propModeReplace,
                                raw.baseAddress?.assumingMemoryBound(to: UInt8.self), count)
        }
    }

    func sendCdeWorkspaceRequest(to wm: Window, name: String) {
        let escaped = name.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let request = "f.goto_workspace \"\(escaped)\""
        request.withCString { text in
            _ = XChangeProperty(display, wm, atom("_DT_WM_REQUEST"), XConst.xaString, 8, 2,
                                UnsafeRawPointer(text).assumingMemoryBound(to: UInt8.self),
                                Int32(request.utf8.count + 1))
        }
        XFlush(display)
    }

    /// Asks dtsession for a session operation; false without a session.
    func sendSessionRequest(_ request: String) -> Bool {
        guard let info = longs(of: root, "_DT_SM_WINDOW_INFO"), info.count >= 2, info[1] > 0 else { return false }
        var ev = XEvent()
        ev.xclient.type = XConst.clientMessage
        ev.xclient.window = Window(info[1])
        ev.xclient.message_type = atom("_DT_SM_WM_PROTOCOL")
        ev.xclient.format = 32
        ev.xclient.data.l = (Int(atom(request)), 0, 0, 0, 0)
        let sent = XSendEvent(display, ev.xclient.window, 0, 0, &ev)
        XFlush(display)
        return sent != 0
    }

    func setCardinals(_ win: Window, _ prop: String, _ values: [Int]) {
        var data = values
        data.withUnsafeMutableBytes { raw in
            _ = XChangeProperty(display, win, atom(prop), XConst.xaCardinal, 32, XConst.propModeReplace,
                                raw.baseAddress?.assumingMemoryBound(to: UInt8.self), Int32(values.count))
        }
    }

    func setAtoms(_ win: Window, _ prop: String, _ names: [String]) {
        var data = names.map { Int(atom($0)) }
        data.withUnsafeMutableBytes { raw in
            _ = XChangeProperty(display, win, atom(prop), XConst.xaAtom, 32, XConst.propModeReplace,
                                raw.baseAddress?.assumingMemoryBound(to: UInt8.self), Int32(names.count))
        }
    }

    /// Чете свойство с формат 32 (CARDINAL/ATOM...) като масив от Int.
    func longs(of win: Window, _ prop: String, max: Int = 64) -> [Int]? {
        var type: Atom = 0
        var format: Int32 = 0
        var nitems: UInt = 0
        var after: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, win, atom(prop), 0, max, 0, 0 /* AnyPropertyType */,
                                        &type, &format, &nitems, &after, &data)
        defer { if let d = data { XFree(d) } }
        guard status == 0, format == 32, nitems > 0, let d = data else { return nil }
        let p = d.withMemoryRebound(to: Int.self, capacity: Int(nitems)) { $0 }
        return (0..<Int(nitems)).map { p[$0] }
    }

    /// Чете `UTF8_STRING` списък (разделен с NUL), напр. `_NET_DESKTOP_NAMES`.
    func stringList(of win: Window, _ prop: String) -> [String]? {
        var type: Atom = 0
        var format: Int32 = 0
        var nitems: UInt = 0
        var after: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, win, atom(prop), 0, 4096, 0, 0,
                                        &type, &format, &nitems, &after, &data)
        defer { if let d = data { XFree(d) } }
        guard status == 0, format == 8, nitems > 0, let d = data else { return nil }
        let bytes = UnsafeBufferPointer(start: d, count: Int(nitems))
        return bytes.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
            .filter { !$0.isEmpty }
    }

    func sendRootMessage(_ type: String, data: [Int]) {
        var ev = XEvent()
        ev.xclient.type = XConst.clientMessage
        ev.xclient.window = root
        ev.xclient.message_type = atom(type)
        ev.xclient.format = 32
        var l = (0, 0, 0, 0, 0)
        if data.count > 0 { l.0 = data[0] }
        if data.count > 1 { l.1 = data[1] }
        if data.count > 2 { l.2 = data[2] }
        ev.xclient.data.l = l
        XSendEvent(display, root, 0, XConst.substructureNotifyMask | XConst.substructureRedirectMask, &ev)
        XFlush(display)
    }

    func activateWindow(_ win: Window) {
        var ev = XEvent()
        ev.xclient.type = XConst.clientMessage
        ev.xclient.window = win
        ev.xclient.message_type = atom("_NET_ACTIVE_WINDOW")
        ev.xclient.format = 32
        ev.xclient.data.l = (2, 0, 0, 0, 0)
        XSendEvent(display, root, 0, XConst.substructureNotifyMask | XConst.substructureRedirectMask, &ev)
        XFlush(display)
    }
}

enum SessionRequest {
    static let lock = "_DT_WM_LOCK_DISPLAY"
    static let exit = "_DT_WM_EXIT_SESSION"
}

/// Decoded icon as a premultiplied Cairo surface: converted once, then
/// composited over whatever the panel has painted below it.
final class IconSurface {
    let surface: OpaquePointer
    let width: Int
    let height: Int

    init?(_ image: RGBAImage) {
        guard image.width > 0, image.height > 0,
              let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(image.width), Int32(image.height))
        else { return nil }
        guard let data = cairo_image_surface_get_data(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        let stride = Int(cairo_image_surface_get_stride(surface))
        for y in 0..<image.height {
            let row = UnsafeMutableRawPointer(data + y * stride).assumingMemoryBound(to: UInt32.self)
            for x in 0..<image.width {
                let pixel = image.pixels[y * image.width + x]
                let alpha = UInt32(pixel.a)
                func premultiplied(_ value: UInt8) -> UInt32 { (UInt32(value) * alpha + 127) / 255 }
                row[x] = alpha << 24 | premultiplied(pixel.r) << 16 | premultiplied(pixel.g) << 8
                    | premultiplied(pixel.b)
            }
        }
        cairo_surface_mark_dirty(surface)
        self.surface = surface
        width = image.width
        height = image.height
    }

    deinit { cairo_surface_destroy(surface) }
}
