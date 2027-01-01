import CCairo
import EDSGeometry
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

extension PanelApp {
    // MARK: - Repainting

    /// Paints the parts of the panel that do not look as they did.
    func redraw() {
        needsRedraw = false
        let damage = scene.update(to: panelParts(), in: PixelRect(x: 0, y: 0, width: windowWidth, height: windowHeight))
        paint(scene, damage, on: canvas)
    }

    func drawPopup() {
        guard let popup else { return }
        let window = PixelRect(x: 0, y: 0, width: popup.canvas.width, height: popup.canvas.height)
        let damage = popupScene.update(to: parts(of: popup), in: window)
        paint(popupScene, damage, on: popup.canvas)
    }

    private func paint(_ scene: PaintedScene<PanelLook>, _ damage: [PixelRect], on canvas: PixmapCanvas) {
        guard !damage.isEmpty else { return }
        scene.forEachPart(in: damage) { part, areas in
            canvas.clipped(to: areas) { draw(part.look, in: part.frame, on: canvas) }
        }
        canvas.present(damage)
    }

    // MARK: - Parts

    private func image(named name: String, size: Int? = nil) -> IconSurface? {
        let targetSize = size ?? metrics.iconSize
        let key = "\(name)|\(targetSize)"
        if let cached = iconCache[key] { return cached }
        let resolution: PanelResolution
        switch targetSize {
        case 48...: resolution = .high
        case 28...: resolution = .medium
        default: resolution = .low
        }
        let decoded = locator.load(name, resolution: resolution)?.resized(toFit: targetSize)
        let img = decoded.flatMap { IconSurface($0) }
        iconCache[key] = img
        return img
    }

    private func drawIcon(named name: String?, in r: PixelRect, on c: PixmapCanvas, fallbackLabel: String,
                          imageSize: Int? = nil) {
        if let name = name, let img = image(named: name, size: imageSize) {
            c.draw(img, at: r.x + (r.width - img.width) / 2, r.y + (r.height - img.height) / 2)
        } else {
            // липсваща икона: вдлъбната кутия с първата буква
            c.fill(r, Palette.background.darker.scaled(1.4))
            c.bevel(r, base: Palette.background, raised: false, thickness: 1)
            c.centeredText(String(fallbackLabel.prefix(1)).uppercased(), in: r, Palette.text)
        }
    }

    /// Panel button, one pixel inside its cell so neighbours stay apart.
    private func drawButton(_ r: PixelRect, label: String = "", active: Bool, centered: Bool = true, on canvas: PixmapCanvas) {
        canvas.withCairo { context in
            PanelControls.button(context, r.insetBy(1, 1), label: label, active: active, centered: centered)
        }
    }

    private func drawArrow(in r: PixelRect, _ direction: PanelControls.ArrowDirection, on canvas: PixmapCanvas) {
        canvas.withCairo { context in
            PanelControls.arrow(context, x: Double(r.x) + Double(r.width) / 2,
                                y: Double(r.y) + Double(r.height) / 2, direction)
        }
    }

    private func draw(_ look: PanelLook, in r: PixelRect, on canvas: PixmapCanvas) {
        let bg = Palette.background
        switch look {
        case .bar:
            canvas.withCairo { PanelControls.bar($0, r) }

        case .handle:
            canvas.bevel(r, base: bg, raised: true, thickness: 1)
            let cx = r.x + r.width / 2
            for dx in [-3, 0, 3] {
                canvas.line(cx + dx, r.y + 6, cx + dx, r.maxY - 7, bg.darker)
                canvas.line(cx + dx + 1, r.y + 6, cx + dx + 1, r.maxY - 7, bg.lighter)
            }

        case .sideFrame:
            canvas.fill(r, PixelColor(0x28313D))

        case .launch(_, let pressed):
            // Shared with dtwm's front panel: orange button, S-curved right edge.
            canvas.withCairo { PanelControls.launchButton($0, r, launchContent, pressed: pressed) }

        case .launcher(let icon, let label, let pressed):
            if pressed { drawButton(r, active: true, on: canvas) }
            let iconSize = min(42, min(r.width - 2, r.height - 2))
            let iconRect = PixelRect(x: r.x + (r.width - iconSize) / 2,
                                y: r.y + (r.height - iconSize) / 2,
                                width: iconSize, height: iconSize)
            drawIcon(named: icon, in: iconRect, on: canvas,
                     fallbackLabel: label, imageSize: iconSize)

        case .button(let label, let active, let centered):
            drawButton(r, label: label, active: active, centered: centered, on: canvas)

        case .taskPage(let backward, let active):
            drawButton(r, active: active, on: canvas)
            drawArrow(in: r, backward ? .left : .right, on: canvas)

        case .upArrow:
            drawArrow(in: r, .up, on: canvas)

        case .lcdClock(let time, let date):
            // Two-line clock shared with dtwm: LCD time above weekday, date, year.
            let face = PixelRect(x: r.x + 3, y: 3, width: max(1, r.width - 6), height: r.height - 6)
            canvas.withCairo { PanelControls.lcdClock($0, face, time: time, date: date) }

        case .control(let face, let label, let pressed):
            drawControl(face, label: label, rect: r, pressed: pressed, on: canvas)

        case .subpanel:
            canvas.fill(r, bg)

        case .subpanelTitle(let title):
            canvas.fill(r, bg.darker)
            canvas.centeredText(title, in: r, PixelColor.white)

        case .subpanelCell(let icon, let name, let label, let hover):
            canvas.bevel(r, base: bg, raised: !hover, thickness: 1)
            let iconRect = PixelRect(x: r.x + (r.width - metrics.iconSize) / 2, y: r.y + metrics.padding,
                                width: metrics.iconSize, height: metrics.iconSize)
            drawIcon(named: icon, in: iconRect, on: canvas, fallbackLabel: label ?? name)
            if let label {
                canvas.centeredText(label, in: PixelRect(x: r.x, y: r.maxY - 16, width: r.width, height: 14), Palette.text)
            }

        case .subpanelFrame:
            canvas.bevel(r, base: bg, raised: true)
        }
    }

    private func drawControl(_ face: ControlFace, label: String?, rect r: PixelRect, pressed: Bool, on canvas: PixmapCanvas) {
        if pressed { drawButton(r, active: true, on: canvas) }

        let off = pressed ? 1 : 0
        let iconRect = PixelRect(
            x: r.x + max(0, (r.width - metrics.iconSize) / 2) + off,
            y: r.y + max(0, (r.height - metrics.iconSize) / 2) + off,
            width: min(metrics.iconSize, r.width), height: min(metrics.iconSize, r.height)
        )

        switch face {
        case .clock(let hour, let minute):
            drawClock(iconRect, hour: hour, minute: minute, on: canvas)
        case .date(let lines):
            drawDate(iconRect, lines, on: canvas)
        case .busy(let busy):
            let d = metrics.iconSize / 2
            let light = PixelRect(x: iconRect.x + (iconRect.width - d) / 2, y: iconRect.y + (iconRect.height - d) / 2,
                             width: d, height: d)
            canvas.ellipse(light, fill: true, busy ? Palette.busyActive : Palette.busyIdle)
            canvas.ellipse(light, fill: false, Palette.background.darker)
        case .icon(let name, let fallback, let mail):
            drawIcon(named: name, in: iconRect, on: canvas, fallbackLabel: fallback)
            if mail {
                let dot = PixelRect(x: iconRect.maxX - 10, y: iconRect.y, width: 9, height: 9)
                canvas.ellipse(dot, fill: true, Palette.mailAlert)
            }
        }

        if let label {
            canvas.centeredText(label, in: PixelRect(x: r.x, y: r.maxY - metrics.labelHeight - 3,
                                                width: r.width, height: metrics.labelHeight), Palette.text)
        }
    }

    private func drawClock(_ r: PixelRect, hour: Double, minute: Double, on canvas: PixmapCanvas) {
        let face = PixelRect(x: r.x + 3, y: r.y + 3, width: r.width - 6, height: r.height - 6)
        canvas.ellipse(face, fill: true, Palette.clockFace)
        canvas.ellipse(face, fill: false, Palette.text)
        let cx = Double(face.x) + Double(face.width) / 2, cy = Double(face.y) + Double(face.height) / 2
        let radius = Double(face.width) / 2 - 2
        for h in 0..<12 {
            let a = Double(h) * 30 * Double.pi / 180
            let inner = radius * (h % 3 == 0 ? 0.78 : 0.88)
            canvas.line(Int(cx + inner * sin(a)), Int(cy - inner * cos(a)),
                        Int(cx + radius * sin(a)), Int(cy - radius * cos(a)), Palette.text)
        }
        func hand(_ deg: Double, _ len: Double, width: Int) {
            let a = deg * Double.pi / 180
            let x2 = Int(cx + len * sin(a)), y2 = Int(cy - len * cos(a))
            for d in 0..<width { canvas.line(Int(cx) + d, Int(cy), x2 + d, y2, Palette.text) }
        }
        hand(hour, radius * 0.5, width: 2)
        hand(minute, radius * 0.8, width: 1)
    }

    private func drawDate(_ r: PixelRect, _ lines: [String], on canvas: PixmapCanvas) {
        let box = PixelRect(x: r.x + 2, y: r.y + 2, width: r.width - 4, height: r.height - 4)
        canvas.fill(box, Palette.clockFace)
        canvas.bevel(box, base: Palette.background, raised: false, thickness: 1)
        let lh = canvas.fontHeight + 2
        var y = box.y + (box.height - lh * lines.count) / 2
        for line in lines {
            canvas.centeredText(line, in: PixelRect(x: box.x, y: y, width: box.width, height: lh), Palette.text)
            y += lh
        }
    }
}
