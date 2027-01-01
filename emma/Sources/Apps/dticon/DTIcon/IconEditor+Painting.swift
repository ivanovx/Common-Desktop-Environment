import CCairo
import EDSGeometry
import EDSImages
import CX11
import Foundation
import Glibc
import MotifGraphics
import MotifX11
import SVGRendering

extension IconEditor {
    var c: OpaquePointer { context! }
    func rgba(_ p: RGBA) {
        cairo_set_source_rgba(c, Double(p.r) / 255, Double(p.g) / 255, Double(p.b) / 255, Double(p.a) / 255)
    }

    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ p: RGBA) {
        rgba(p)
        cairo_rectangle(c, x, y, w, h)
        cairo_fill(c)
    }

    func text(_ s: String, _ x: Double, _ y: Double, _ p: RGBA = RGBA(r: 25, g: 30, b: 35, a: 255), size: Double = 13) {
        rgba(p)
        cairo_select_font_face(c, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
        cairo_set_font_size(c, size)
        s.withCString {
            cairo_move_to(c, x, y)
            cairo_show_text(c, $0)
        }
    }

    /// The window is painted once, after the events at hand.
    func draw() { needsPaint = true }

    /// Paints the parts of the window that do not look as they did.
    func paint() {
        let damage = scene.update(to: iconParts(), in: PixelRect(x: 0, y: 0, width: width, height: height))
        guard !damage.isEmpty else { return }
        cairo_save(c)
        CairoDrawing.clip(c, to: damage)
        // Nothing is seen on the screen before it is finished.
        cairo_push_group_with_content(c, CAIRO_CONTENT_COLOR)
        scene.forEachPart(in: damage) { part, areas in
            cairo_save(c)
            CairoDrawing.clip(c, to: areas)
            draw(part.look, in: part.frame)
            cairo_restore(c)
        }
        cairo_pop_group_to_source(c)
        cairo_paint(c)
        cairo_restore(c)
        if let surface { cairo_surface_flush(surface) }
    }

    private func draw(_ look: IconLook, in frame: PixelRect) {
        let x = Double(frame.x), y = Double(frame.y), width = Double(frame.width), height = Double(frame.height)
        func fill(_ color: RGBA) { rect(x, y, width, height, color) }
        switch look {
        case .background: fill(RGBA(r: 224, g: 225, b: 227, a: 255))
        case .menuBar:
            fill(RGBA(r: 198, g: 199, b: 202, a: 255))
            text("File     Edit     View     Image     Help", 12, 23, size: 14)
        case .toolbar: fill(RGBA(r: 210, g: 211, b: 213, a: 255))
        case .action(let icon, let label):
            fill(RGBA(r: 226, g: 227, b: 229, a: 255))
            drawSVG(icon, frame.x + 2, 47, 21)
            text(label, x + 25, 64, size: 9)
        case .toolPanel: fill(RGBA(r: 206, g: 207, b: 209, a: 255))
        case .label(let string, let size): text(string, x, y + 15, size: size)
        case .tool(let name, let isActive):
            fill(isActive ? RGBA(r: 178, g: 203, b: 233, a: 255) : RGBA(r: 222, g: 223, b: 225, a: 255))
            text(name, x + 10, y + 16, size: 10)
        case .swatch(let color, let isActive):
            fill(color)
            if isActive { outline(frame, RGBA(r: 20, g: 20, b: 20, a: 255)) }
        case .customColor:
            fill(RGBA(r: 222, g: 223, b: 225, a: 255))
            text("Custom color…", x + 10, y + 18, size: 11)
        case .canvas: fill(RGBA(r: 90, g: 91, b: 94, a: 255))
        case .tile(let tile): draw(tile, in: frame)
        case .grid(let scale): drawGrid(frame, scale: scale)
        case .selection: outline(frame, RGBA(r: 30, g: 75, b: 130, a: 255))
        case .path(let points, let color, let width):
            rgba(color)
            cairo_set_line_width(c, Double(width))
            cairo_set_line_cap(c, CAIRO_LINE_CAP_ROUND)
            for point in points { cairo_line_to(c, Double(point.x), Double(point.y)) }
            cairo_stroke(c)
        case .hotSpot:
            rgba(RGBA(r: 220, g: 30, b: 30, a: 255))
            cairo_set_line_width(c, 1)
            cairo_move_to(c, x, y + 5)
            cairo_line_to(c, x + 10, y + 5)
            cairo_move_to(c, x + 5, y)
            cairo_line_to(c, x + 5, y + 10)
            cairo_stroke(c)
        case .prompt(let string):
            fill(RGBA(r: 242, g: 239, b: 220, a: 255))
            text(string, 12, y + 26, size: 13)
        case .status(let string):
            fill(RGBA(r: 190, g: 191, b: 194, a: 255))
            text(string, 12, y + 23, size: 11)
        }
    }

    private func outline(_ frame: PixelRect, _ color: RGBA) {
        rgba(color)
        cairo_set_line_width(c, 2)
        cairo_rectangle(c, Double(frame.x), Double(frame.y), Double(frame.width), Double(frame.height))
        cairo_stroke(c)
    }

    /// Neighbours of one colour are one rectangle.
    private func draw(_ tile: PixelTile, in frame: PixelRect) {
        let shade: UInt8 = tile.isLight ? 240 : 218
        let empty = RGBA(r: shade, g: shade, b: shade, a: 255)
        func color(_ index: Int) -> RGBA { tile.pixels[index].a == 0 ? empty : tile.pixels[index] }
        for row in 0..<tile.pixels.count / tile.width {
            var start = 0
            while start < tile.width {
                let current = color(row * tile.width + start)
                var end = start + 1
                while end < tile.width, color(row * tile.width + end) == current { end += 1 }
                rect(Double(frame.x + start * tile.scale), Double(frame.y + row * tile.scale),
                     Double((end - start) * tile.scale), Double(tile.scale), current)
                start = end
            }
        }
    }

    private func drawGrid(_ frame: PixelRect, scale: Int) {
        rgba(RGBA(r: 130, g: 132, b: 135, a: 130))
        cairo_set_line_width(c, 0.5)
        for x in stride(from: frame.x, through: frame.maxX, by: scale) {
            cairo_move_to(c, Double(x), Double(frame.y))
            cairo_line_to(c, Double(x), Double(frame.maxY))
        }
        for y in stride(from: frame.y, through: frame.maxY, by: scale) {
            cairo_move_to(c, Double(frame.x), Double(y))
            cairo_line_to(c, Double(frame.maxX), Double(y))
        }
        cairo_stroke(c)
    }

    func drawSVG(_ name: String, _ x: Int, _ y: Int, _ size: Int) {
        let pixelSize = DisplayScale.physical(size)
        guard let pixels = icon(name, pixelSize: pixelSize) else {
            text("◆", Double(x + 4), Double(y + 19))
            return
        }
        pixels.withUnsafeBytes { raw in
            guard let data = raw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                let surf = cairo_image_surface_create_for_data(
                    UnsafeMutablePointer(mutating: data), CAIRO_FORMAT_ARGB32, Int32(pixelSize), Int32(pixelSize),
                    Int32(pixelSize * 4))
            else { return }
            cairo_surface_set_device_scale(surf, Double(DisplayScale.factor), Double(DisplayScale.factor))
            cairo_set_source_surface(c, surf, Double(x), Double(y))
            cairo_paint(c)
            cairo_surface_destroy(surf)
        }
    }

    /// Looked for and drawn once; nil is a missing icon.
    func icon(_ name: String, pixelSize: Int) -> [UInt32]? {
        if let known = iconCache[name] { return known }
        var pixels = [UInt32](repeating: 0, count: pixelSize * pixelSize)
        let isDrawn = findIcon(name).map { path in
            pixels.withUnsafeMutableBufferPointer {
                renderSVG(path, Int32(pixelSize), Int32(pixelSize), $0.baseAddress, $0.count) != 0
            }
        } ?? false
        iconCache[name] = .some(isDrawn ? pixels : nil)
        return iconCache[name] ?? nil
    }

    private func findIcon(_ name: String) -> String? {
        guard !iconsPath.isEmpty else { return nil }
        let fm = FileManager.default
        for dir in (try? fm.contentsOfDirectory(atPath: iconsPath)) ?? [] {
            let p = "\(iconsPath)/\(dir)/\(name)"
            if fm.fileExists(atPath: p) { return p }
        }
        let p = "\(iconsPath)/\(name)"
        return fm.fileExists(atPath: p) ? p : nil
    }

    func palette(_ i: Int) -> RGBA {
        [
            RGBA(r: 30, g: 90, b: 190, a: 255), RGBA(r: 200, g: 40, b: 40, a: 255), RGBA(r: 40, g: 150, b: 60, a: 255),
            RGBA(r: 245, g: 190, b: 30, a: 255), RGBA(r: 40, g: 40, b: 40, a: 255),
            RGBA(r: 255, g: 255, b: 255, a: 255), RGBA(r: 150, g: 65, b: 170, a: 255), RGBA.transparent,
        ][i]
    }
}
