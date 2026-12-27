import CDEText
import CCairo
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

extension PanelApp {
    func drawPopup() {
        guard let p = popup else { return }
        let c = p.canvas
        let bg = Palette.background
        c.fill(Rect(x: 0, y: 0, width: c.width, height: c.height), bg)
        if let title = p.node.spec.title, p.titleHeight > 0 {
            c.fill(Rect(x: 0, y: 0, width: c.width, height: p.titleHeight), bg.darker)
            c.centeredText(title, in: Rect(x: 0, y: 0, width: c.width, height: p.titleHeight), RGB(0xFFFFFF))
        }
        for (i, cell) in p.cells.enumerated() {
            let ctrl = p.node.controls[i]
            c.bevel(cell, base: bg, raised: p.hover != i, thickness: 1)
            let iconRect = Rect(x: cell.x + (cell.width - metrics.iconSize) / 2, y: cell.y + metrics.padding,
                                width: metrics.iconSize, height: metrics.iconSize)
            drawIcon(named: ctrl.icon, in: iconRect, on: c, fallbackLabel: ctrl.label ?? ctrl.name)
            if let label = ctrl.label {
                c.centeredText(label, in: Rect(x: cell.x, y: cell.maxY - 16, width: cell.width, height: 14), Palette.text)
            }
        }
        c.bevel(Rect(x: 0, y: 0, width: c.width, height: c.height), base: bg, raised: true)
        c.present()
    }

    // MARK: - Рисуване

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

    private func drawIcon(named name: String?, in r: Rect, on c: XCanvas, fallbackLabel: String,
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

    func redraw() {
        needsRedraw = false
        canvas.withCairo { context in
            PanelControls.bar(context, PixelRect(x: 0, y: 0, width: windowWidth, height: windowHeight))
        }
        for item in layout.items { draw(item, state) }

        canvas.present()
    }

    /// Panel button, one pixel inside its cell so neighbours stay apart.
    private func drawButton(_ r: Rect, label: String = "", active: Bool, centered: Bool = true) {
        canvas.withCairo { context in
            PanelControls.button(context, PixelRect(x: r.x + 1, y: r.y + 1, width: r.width - 2, height: r.height - 2),
                                 label: label, active: active, centered: centered)
        }
    }

    private func drawArrow(in r: Rect, _ direction: PanelControls.ArrowDirection) {
        canvas.withCairo { context in
            PanelControls.arrow(context, x: Double(r.x) + Double(r.width) / 2,
                                y: Double(r.y) + Double(r.height) / 2, direction)
        }
    }

    private func draw(_ item: LayoutItem, _ snap: PanelState) {
        let bg = Palette.background
        let r = item.rect
        switch item.kind {
        case .handle:
            canvas.bevel(r, base: bg, raised: true, thickness: 1)
            let cx = r.x + r.width / 2
            for dx in [-3, 0, 3] {
                canvas.line(cx + dx, r.y + 6, cx + dx, r.maxY - 7, bg.darker)
                canvas.line(cx + dx + 1, r.y + 6, cx + dx + 1, r.maxY - 7, bg.lighter)
            }

        case .sideFrame:
            canvas.fill(r, RGB(0x28313D))

        case .startButton:
            // Shared with dtwm's front panel: orange button, S-curved right edge.
            let isPressed = pressed == item.kind || (launchMenu != nil && !isPanelMenu)
            canvas.withCairo { context in
                PanelControls.launchButton(context, PixelRect(x: r.x, y: r.y, width: r.width, height: r.height),
                                           label: "Launch", pressed: isPressed)
            }

        case .fileManager, .textEditor:
            if pressed == item.kind { drawButton(r, active: true) }
            let iconName = item.kind == .fileManager ? "Fphome" : "Dtpenpd"
            let label = item.kind == .fileManager ? "File Manager" : "Text Editor"
            let iconSize = min(42, min(r.width - 2, r.height - 2))
            let iconRect = Rect(x: r.x + (r.width - iconSize) / 2,
                                y: r.y + (r.height - iconSize) / 2,
                                width: iconSize, height: iconSize)
            drawIcon(named: iconName, in: iconRect, on: canvas,
                     fallbackLabel: label, imageSize: iconSize)

        case .activeWindow(let index):
            guard clients.indices.contains(index) else { return }
            let client = clients[index]
            drawButton(r, label: client.isMinimized ? "· \(client.title)" : client.title,
                       active: client.isActive || pressed == item.kind, centered: false)

        case .taskPage(let backward):
            drawButton(r, active: pressed == item.kind)
            drawArrow(in: r, backward ? .left : .right)

        case .clock:
            drawLCDClock(r, snap.now)

        case .subpanelArrow:
            drawArrow(in: r, .up)

        case .workspace(let i):
            let active = i == currentWorkspace
            let name = i < workspaceNames.count ? workspaceNames[i] : "\(i + 1)"
            drawButton(r, label: r.width < 60 ? "\(i + 1)" : name, active: active)

        case .control(let b, let i):
            drawControl(config.boxes[b].controls[i].control, rect: r, pressed: pressed == item.kind,
                        key: animationKey(item.kind), snap)

        case .switchControl(let i):
            if let sw = config.workspaceSwitch {
                drawControl(sw.controls[i], rect: r, pressed: pressed == item.kind,
                            key: animationKey(item.kind), snap)
            }
        }
    }

    private func drawControl(_ c: ControlSpec, rect r: Rect, pressed isPressed: Bool, key: String,
                             _ snap: PanelState) {
        let bg = Palette.background
        if c.type == .blank { return }
        if isPressed { drawButton(r, active: true) }

        let off = isPressed ? 1 : 0
        let iconRect = Rect(
            x: r.x + max(0, (r.width - metrics.iconSize) / 2) + off,
            y: r.y + max(0, (r.height - metrics.iconSize) / 2) + off,
            width: min(metrics.iconSize, r.width), height: min(metrics.iconSize, r.height)
        )

        switch c.type {
        case .clock:
            drawClock(iconRect, snap.now)
        case .date:
            drawDate(iconRect, snap.now, format: c.dateFormat)
        case .busy:
            let busy = busyEnd.map { Date() < $0 } ?? false
            let d = metrics.iconSize / 2
            let light = Rect(x: iconRect.x + (iconRect.width - d) / 2, y: iconRect.y + (iconRect.height - d) / 2,
                             width: d, height: d)
            canvas.ellipse(light, fill: true, busy ? Palette.busyActive : Palette.busyIdle)
            canvas.ellipse(light, fill: false, bg.darker)
        case .icon, .file, .client, .blank:
            var name = c.icon
            if c.monitorType != .none, snap.monitors[monitorKey(c)]?.hasContent == true,
               let alt = c.alternateIcon {
                name = alt
            }
            if let a = animations[key] {
                let elapsed = Int(Date().timeIntervalSince(a.start) * 1000)
                var t = 0
                var frame: String?
                for f in a.animation.frames {
                    t += max(f.delayMs, 40)
                    if elapsed < t { frame = f.image; break }
                }
                if let frame = frame { name = frame } else { animations[key] = nil }
            }
            drawIcon(named: name, in: iconRect, on: canvas, fallbackLabel: c.label ?? c.name)
            if c.monitorType == .mail, snap.monitors[monitorKey(c)]?.hasContent == true, c.alternateIcon == nil {
                let dot = Rect(x: iconRect.maxX - 10, y: iconRect.y, width: 9, height: 9)
                canvas.ellipse(dot, fill: true, Palette.mailAlert)
            }
        }

        if metrics.labelHeight > 0, let label = c.label {
            canvas.centeredText(label, in: Rect(x: r.x, y: r.maxY - metrics.labelHeight - 3,
                                                width: r.width, height: metrics.labelHeight), Palette.text)
        }
    }

    private func drawClock(_ r: Rect, _ now: Date) {
        let face = Rect(x: r.x + 3, y: r.y + 3, width: r.width - 6, height: r.height - 6)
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
        let angles = DateFormatting.clockAngles(now)
        func hand(_ deg: Double, _ len: Double, width: Int) {
            let a = deg * Double.pi / 180
            let x2 = Int(cx + len * sin(a)), y2 = Int(cy - len * cos(a))
            for d in 0..<width { canvas.line(Int(cx) + d, Int(cy), x2 + d, y2, Palette.text) }
        }
        hand(angles.hour, radius * 0.5, width: 2)
        hand(angles.minute, radius * 0.8, width: 1)
    }

    /// Two-line clock shared with dtwm: LCD time above weekday, date, year.
    private func drawLCDClock(_ r: Rect, _ now: Date) {
        let face = Rect(x: r.x + 3, y: 3, width: max(1, r.width - 6), height: r.height - 6)
        let time = TimeText.string(now.timeIntervalSince1970, "%H:%M")
        let date = TimeText.string(now.timeIntervalSince1970, "%a %-d %b %Y", .user)
        canvas.withCairo { context in
            PanelControls.lcdClock(context, PixelRect(x: face.x, y: face.y, width: face.width,
                                                      height: face.height), time: time, date: date)
        }
    }

    private func drawDate(_ r: Rect, _ now: Date, format: String?) {
        let box = Rect(x: r.x + 2, y: r.y + 2, width: r.width - 4, height: r.height - 4)
        canvas.fill(box, Palette.clockFace)
        canvas.bevel(box, base: Palette.background, raised: false, thickness: 1)
        let lines = DateFormatting.format(now, format).components(separatedBy: "\n")
        let lh = canvas.fontHeight + 2
        var y = box.y + (box.height - lh * lines.count) / 2
        for line in lines {
            canvas.centeredText(line, in: Rect(x: box.x, y: y, width: box.width, height: lh), Palette.text)
            y += lh
        }
    }
}
