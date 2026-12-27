import CX11
import MotifX11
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
    private var colorCache: [RGB: UInt] = [:]
    private var font: UnsafeMutablePointer<XFontStruct>?

    private(set) var window: Window = 0
    private(set) var gc: GC?
    private(set) var backing: Pixmap = 0
    private(set) var width = 1
    private(set) var height = 1

    init?(display: OpaquePointer, fonts: [String]? = nil) {
        self.display = display
        DisplayScale.configure(display)
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        guard let v = XDefaultVisual(display, screen) else { return nil }
        visual = v
        depth = XDefaultDepth(display, screen)
        colormap = XDefaultColormap(display, screen)
        let candidates = fonts ?? ["-*-helvetica-medium-r-normal-*-12-*-*-*-*-*-iso8859-1",
                                   "-*-*-medium-r-normal-*-12-*-*-*-*-*-*-*", "fixed", "6x13"]
        for name in candidates {
            if let f = XLoadQueryFont(display, Self.scaledFont(name)) { font = f; break }
        }
    }

    var screenWidth: Int { DisplayScale.screenWidth(display, screen) }
    var screenHeight: Int { DisplayScale.screenHeight(display, screen) }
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

    /// Създава прозорец, който се показва след `map()`; `overrideRedirect` е за изскачащи менюта.
    func makeWindow(x: Int, y: Int, width w: Int, height h: Int, overrideRedirect: Bool,
                    eventMask: Int) -> Window {
        let win = XCreateSimpleWindow(display, root, px(x), px(y), size(max(w, 1)), size(max(h, 1)),
                                      0, 0, UInt(Palette.background.value))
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
        window = win
        gc = XCreateGC(display, win, 0, nil)
        if let f = font, let gc = gc { XSetFont(display, gc, f.pointee.fid) }
        resizeBuffer(width: w, height: h)
    }

    func resizeBuffer(width w: Int, height h: Int) {
        if backing != 0 { XFreePixmap(display, backing) }
        width = max(w, 1)
        height = max(h, 1)
        backing = XCreatePixmap(display, window, size(width), size(height), UInt32(depth))
    }

    /// Runs `body` with all drawing kept inside `rects`.
    func clipped(to rects: [PixelRect], _ body: () -> Void) {
        guard let gc else { return }
        var area = rects.map {
            XRectangle(x: Int16(clamping: px($0.x)), y: Int16(clamping: px($0.y)),
                       width: UInt16(clamping: size($0.width)), height: UInt16(clamping: size($0.height)))
        }
        XSetClipRectangles(display, gc, 0, 0, &area, Int32(area.count), 0 /* Unsorted */)
        body()
        XSetClipMask(display, gc, 0)
    }

    /// Copies `rects` of the back buffer to the window.
    func present(_ rects: [PixelRect]) {
        guard let gc = gc else { return }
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
        _ = XAllocColor(display, colormap, &xc)
        colorCache[c] = xc.pixel
        return xc.pixel
    }

    private func setFG(_ c: RGB) {
        if let gc = gc { XSetForeground(display, gc, pixel(c)) }
    }

    // MARK: Примитиви

    func fill(_ r: Rect, _ c: RGB) {
        guard let gc = gc, r.width > 0, r.height > 0 else { return }
        setFG(c)
        XFillRectangle(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height))
    }

    func line(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int, _ c: RGB) {
        guard let gc = gc else { return }
        setFG(c)
        if DisplayScale.factor > 1, x1 == x2 || y1 == y2 {
            // Цели логически пиксели, както в мащаб 1.
            XFillRectangle(display, backing, gc, px(min(x1, x2)), px(min(y1, y2)), size(abs(x2 - x1) + 1), size(abs(y2 - y1) + 1))
        } else {
            XDrawLine(display, backing, gc, px(x1), px(y1), px(x2), px(y2))
        }
    }

    func ellipse(_ r: Rect, fill filled: Bool, _ c: RGB) {
        guard let gc = gc else { return }
        setFG(c)
        if filled {
            XFillArc(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height), 0, 360 * 64)
        } else {
            XDrawArc(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height), 0, 360 * 64)
        }
    }

    func triangle(_ p: [(Int, Int)], _ c: RGB) {
        guard let gc = gc, p.count == 3 else { return }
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
        guard let gc = gc, font != nil, !s.isEmpty else { return }
        setFG(c)
        XDrawString(display, backing, gc, px(x), px(y), s, Int32(s.utf8.count))
    }

    /// Рисува ISO-8859-1 байтове (core шрифтове).
    func textBytes(_ bytes: [CChar], x: Int, baseline y: Int, _ c: RGB) {
        guard let gc = gc, font != nil, !bytes.isEmpty else { return }
        setFG(c)
        bytes.withUnsafeBufferPointer { p in
            let advance = charWidth
            guard DisplayScale.factor > 1, font.map({ Int($0.pointee.max_bounds.width) }) != DisplayScale.physical(advance) else {
                XDrawString(display, backing, gc, px(x), px(y), p.baseAddress, Int32(bytes.count))
                return
            }
            // Ширината на буквата не е цяло число логически пиксели: всяка на мястото си.
            for index in bytes.indices {
                XDrawString(display, backing, gc, px(x + index * advance), px(y), p.baseAddress.map { $0 + index }, 1)
            }
        }
    }

    var fontAscent: Int { font.map { Self.logicalUp($0.pointee.ascent) } ?? 10 }
    var charWidth: Int { max(1, textWidth("M")) }

    func centeredText(_ s: String, in r: Rect, _ c: RGB) {
        let w = textWidth(s)
        text(s, x: r.x + max(0, (r.width - w) / 2), baseline: r.y + (r.height + fontHeight) / 2 - 2, c)
    }

    // MARK: Свойства / съобщения

    func atom(_ name: String) -> Atom { XInternAtom(display, name, 0) }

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
}
