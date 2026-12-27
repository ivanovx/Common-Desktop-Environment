import CCairo
import CX11
import Foundation
import Glibc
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
    func paint() {
        rect(0, 0, Double(width), Double(height), RGBA(r: 224, g: 225, b: 227, a: 255))
        rect(0, 0, Double(width), 36, RGBA(r: 198, g: 199, b: 202, a: 255))
        text("File     Edit     View     Image     Help", 12, 23, size: 14)
        rect(0, 36, Double(width), 48, RGBA(r: 210, g: 211, b: 213, a: 255))
        paintToolbar()
        paintTools()
        paintColors()
        paintCanvas()
        if let prompt {
            rect(0, Double(height - 64), Double(width - 180), 64, RGBA(r: 242, g: 239, b: 220, a: 255))
            text(prompt + promptValue, 12, Double(height - 38), size: 13)
        }
        paintStatusLine()
        if let surface { cairo_surface_flush(surface) }
    }

    private func paintToolbar() {
        let actions = [
            ("document-new-symbolic.svg", "New"), ("document-open-symbolic.svg", "Open"),
            ("document-save-symbolic.svg", "Save"), ("document-save-as-symbolic.svg", "Save As"),
            ("edit-undo-symbolic.svg", "Undo"), ("edit-cut-symbolic.svg", "Cut"), ("edit-copy-symbolic.svg", "Copy"),
            ("edit-paste-symbolic.svg", "Paste"), ("object-rotate-right-symbolic.svg", "Rotate"),
            ("object-flip-horizontal-symbolic.svg", "Flip H"), ("object-flip-vertical-symbolic.svg", "Flip V"),
            ("zoom-fit-best-symbolic.svg", "Resize"), ("view-grid-symbolic.svg", "Grid"),
            ("view-grid-symbolic.svg", "Fill"),
        ]
        for (i, item) in actions.enumerated() {
            let x = 6 + i * 66
            rect(Double(x), 42, 63, 36, RGBA(r: 226, g: 227, b: 229, a: 255))
            drawSVG(item.0, x + 2, 47, 21)
            text(item.1, Double(x + 25), 64, size: 9)
        }
    }

    private func paintTools() {
        let left = Double(width - 180)
        rect(left, 84, 180, Double(height - 120), RGBA(r: 206, g: 207, b: 209, a: 255))
        text("Tools", left + 12, 105, size: 13)
        for (i, t) in Tool.allCases.enumerated() {
            let y = 110 + i * 27
            rect(
                left + 8, Double(y), 164, 23,
                t == tool ? RGBA(r: 178, g: 203, b: 233, a: 255) : RGBA(r: 222, g: 223, b: 225, a: 255))
            text(t.rawValue, left + 18, Double(y + 16), size: 10)
        }
    }

    private func paintColors() {
        let left = Double(width - 180)
        text("Color", left + 12, 465, size: 13)
        for i in 0..<8 {
            let p = palette(i)
            rect(left + 12 + Double((i % 4) * 36), Double(475 + (i / 4) * 30), 28, 24, p)
            if color == p {
                rgba(RGBA(r: 20, g: 20, b: 20, a: 255))
                cairo_set_line_width(c, 2)
                cairo_rectangle(c, left + 12 + Double((i % 4) * 36), Double(475 + (i / 4) * 30), 28, 24)
                cairo_stroke(c)
            }
        }
        rect(left + 12, 540, 146, 26, RGBA(r: 222, g: 223, b: 225, a: 255))
        text("Custom color…", left + 22, 558, size: 11)
    }

    /// The icon, its grid and what is being drawn on it.
    private func paintCanvas() {
        let (scale, ox, oy) = canvasGeometry
        let canvasW = doc.width * scale
        let canvasH = doc.height * scale
        rect(
            Double(ox - 1), Double(oy - 1), Double(canvasW + 2), Double(canvasH + 2), RGBA(r: 90, g: 91, b: 94, a: 255))
        for y in 0..<doc.height {
            for x in 0..<doc.width {
                let p = doc[x, y]
                if p.a == 0 {
                    let shade = ((x / 8 + y / 8) % 2) == 0 ? 240.0 : 218.0
                    rect(
                        Double(ox + x * scale), Double(oy + y * scale), Double(scale), Double(scale),
                        RGBA(r: UInt8(shade), g: UInt8(shade), b: UInt8(shade), a: 255))
                } else {
                    rect(Double(ox + x * scale), Double(oy + y * scale), Double(scale), Double(scale), p)
                }
            }
        }
        if gridEnabled && scale >= 6 {
            rgba(RGBA(r: 130, g: 132, b: 135, a: 130))
            cairo_set_line_width(c, 0.5)
            for x in 0...doc.width {
                cairo_move_to(c, Double(ox + x * scale), Double(oy))
                cairo_line_to(c, Double(ox + x * scale), Double(oy + canvasH))
            }
            for y in 0...doc.height {
                cairo_move_to(c, Double(ox), Double(oy + y * scale))
                cairo_line_to(c, Double(ox + canvasW), Double(oy + y * scale))
            }
            cairo_stroke(c)
        }
        if let (sx, sy, sw, sh) = selection {
            rgba(RGBA(r: 30, g: 75, b: 130, a: 255))
            cairo_set_line_width(c, 2)
            cairo_rectangle(c, Double(ox + sx * scale), Double(oy + sy * scale), Double(sw * scale), Double(sh * scale))
            cairo_stroke(c)
        }
        if !pathPoints.isEmpty {
            rgba(color)
            cairo_set_line_width(c, Double(max(1, scale)))
            cairo_set_line_cap(c, CAIRO_LINE_CAP_ROUND)
            cairo_move_to(
                c, Double(ox + pathPoints[0].0 * scale + scale / 2), Double(oy + pathPoints[0].1 * scale + scale / 2))
            for p in pathPoints.dropFirst() {
                cairo_line_to(c, Double(ox + p.0 * scale + scale / 2), Double(oy + p.1 * scale + scale / 2))
            }
            if let cursor {
                cairo_line_to(c, Double(ox + cursor.0 * scale + scale / 2), Double(oy + cursor.1 * scale + scale / 2))
            }
            cairo_stroke(c)
        }
        if let hotspot = doc.hotSpot {
            rgba(RGBA(r: 220, g: 30, b: 30, a: 255))
            cairo_set_line_width(c, 1)
            let hx = Double(ox + hotspot.0 * scale)
            let hy = Double(oy + hotspot.1 * scale)
            cairo_move_to(c, hx - 5, hy)
            cairo_line_to(c, hx + 5, hy)
            cairo_move_to(c, hx, hy - 5)
            cairo_line_to(c, hx, hy + 5)
            cairo_stroke(c)
        }
    }

    private func paintStatusLine() {
        rect(0, Double(height - 36), Double(width), 36, RGBA(r: 190, g: 191, b: 194, a: 255))
        text(
            "\(doc.width) × \(doc.height) px     \(currentURL?.lastPathComponent ?? "Untitled")     \(message)", 12,
            Double(height - 13), size: 11)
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
            RGBA(r: 255, g: 255, b: 255, a: 255), RGBA(r: 150, g: 65, b: 170, a: 255), RGBA.clear,
        ][i]
    }
}
