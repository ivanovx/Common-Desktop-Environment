import CDEGeometry
import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

extension FileView {
    // MARK: - Разположение на елементите

    var contentRect: PixelRect {
        PixelRect(x: 0, y: menuH + toolbarH + pathH, width: width,
             height: max(1, height - menuH - toolbarH - pathH - statusH))
    }

    var treeWidth: Int { max(0, min(width - 1, min(220, max(130, width / 4)))) }

    var filePaneRect: PixelRect {
        let x = min(width, treeWidth + 4)
        return PixelRect(x: x, y: contentRect.y, width: max(1, width - x), height: contentRect.height)
    }

    var cell: (w: Int, h: Int) {
        switch view {
        case .largeIcon: return (100, 88)
        case .smallIcon: return (176, 22)
        case .noIcon: return (150, 18)
        case .attributes: return (max(filePaneRect.width - 16, 100), 20)
        }
    }

    var columns: Int { max(1, (filePaneRect.width - 16) / cell.w) }
    var contentHeight: Int { ((entries.count + columns - 1) / columns) * cell.h + 8 }

    func clampScroll() {
        scroll = max(0, min(scroll, max(0, contentHeight - contentRect.height)))
    }

    func itemRect(_ i: Int) -> PixelRect {
        let c = cell, col = i % columns, row = i / columns
        return PixelRect(x: filePaneRect.x + 5 + col * c.w, y: contentRect.y + 4 + row * c.h - scroll, width: c.w, height: c.h)
    }

    /// The entries whose cells may have pixels in `rect`.
    func items(in rect: PixelRect) -> [Int] {
        guard !entries.isEmpty, !rect.isEmpty else { return [] }
        let c = cell, columns = columns, origin = itemRect(0)
        let rows = max(0, (rect.y - origin.y) / c.h)...max(0, (rect.maxY - 1 - origin.y) / c.h)
        let across = max(0, (rect.x - origin.x) / c.w)...max(0, (rect.maxX - 1 - origin.x) / c.w)
        return rows.flatMap { row in
            across.compactMap { column in
                let index = row * columns + column
                return column < columns && index < entries.count && itemRect(index).intersects(rect) ? index : nil
            }
        }
    }

    func itemIndex(atX x: Int, y: Int) -> Int? {
        guard filePaneRect.contains(x: x, y: y) else { return nil }
        return items(in: PixelRect(x: x, y: y, width: 1, height: 1)).first
    }

    // MARK: - Рисуване

    /// Paints the parts of the window that do not look as they did.
    func redraw() {
        needsRedraw = false
        // Corrects the scroll positions too.
        let parts = fileParts()
        let damage = scene.update(to: parts, in: PixelRect(x: 0, y: 0, width: width, height: height), moving: scrolledPane(),
                                  isUniform: { $0 == .background || $0 == .tree })
        guard !damage.isEmpty else { return }
        canvas.begin()
        if let shift = damage.shift { canvas.move(shift) }
        scene.forEachPart(in: damage.rects) { part, areas in
            canvas.clipped(to: areas) { draw(part.look, in: part.frame) }
        }
        canvas.present(damage.presented)
    }

    /// How far the files, or else the tree, went since the last picture.
    private func scrolledPane() -> SceneShift {
        defer { painted = (scroll, treeScroll) }
        if scroll != painted.scroll {
            var pane = filePaneRect
            pane.width = max(0, pane.width - 10) // without the scroll bar
            return SceneShift(pane, by: painted.scroll - scroll)
        }
        let tree = PixelRect(x: 0, y: contentRect.y, width: treeWidth, height: contentRect.height)
        return SceneShift(tree, by: painted.treeScroll - treeScroll)
    }

    private func draw(_ look: FileLook, in r: PixelRect) {
        switch look {
        case .background: canvas.fill(r, area)
        case .item(let item): drawItem(item, r)
        case .band: canvas.band(r, selection)
        case .renameField(let editor), .locationField(let editor):
            if case .locationField = look { drawField(r) }
            if let cairo = canvas.cairo { RenameField.paint(cairo, editor, in: r) }
        case .tree: canvas.fill(r, treeBackground)
        case .treeRow(let label, let depth, let current, let expanded):
            drawTreeRow(label, depth: depth, current: current, expanded: expanded, in: r)
        case .treeEdge:
            canvas.line(r.x, r.y, r.x, r.maxY, chrome.darker)
            canvas.line(r.x + 1, r.y, r.x + 1, r.maxY, chrome.lighter)
        case .scrollTrack: canvas.fill(r, chrome.darker.scaled(1.3))
        case .scrollThumb:
            canvas.fill(r, chrome)
            canvas.bevel(r, base: chrome, raised: true, thickness: 1)
        case .menuBar, .toolbar:
            canvas.fill(r, chrome)
            canvas.line(0, r.maxY - 1, r.width, r.maxY - 1, chrome.darker)
        case .menuButton(let label, let open):
            if open { canvas.bevel(r, base: chrome, raised: false, thickness: 1) }
            canvas.centeredText(label, in: r, PixelColor.black)
        case .toolButton(let id, let label, let active):
            canvas.bevel(r, base: chrome, raised: !active, thickness: 1)
            drawToolbarIcon(id, centerX: r.x + r.width / 2, y: r.y + 3)
            canvas.centeredText(label, in: PixelRect(x: r.x, y: r.maxY - 16, width: r.width, height: 13), PixelColor.black)
        case .pathBar:
            canvas.fill(r, chrome)
            canvas.text("Location:", x: 7, baseline: r.y + 18, PixelColor.black)
            canvas.line(0, r.maxY - 1, r.width, r.maxY - 1, chrome.darker)
        case .location(let path):
            drawField(r)
            canvas.text(fit(path, r.width - 10), x: r.x + 5, baseline: r.y + 14, PixelColor.black)
        case .statusBar:
            canvas.fill(r, chrome)
            canvas.line(0, r.y, r.width, r.y, chrome.lighter)
        case .statusText(let text):
            canvas.text(fit(text, r.width - 12), x: 6, baseline: r.maxY - 6, PixelColor.black)
        case .showAll(let on): drawShowAll(on, in: r)
        }
    }

    private func fit(_ s: String, _ maxW: Int) -> String { TextLayout.fit(s, width: maxW, size: FileCanvas.fontSize) }

    func renameRect(_ name: String, _ editor: TextEditor) -> PixelRect? {
        guard let index = entries.firstIndex(where: { $0.name == name }) else { return nil }
        let r = itemRect(index)
        let wanted = Int(TextLayout.width(editor.text, size: 11)) + 18
        if view == .largeIcon {
            let w = min(filePaneRect.width - 4, min(260, max(r.width - 6, wanted)))
            let x = max(filePaneRect.x + 2, min(filePaneRect.maxX - w - 2, r.x + (r.width - w) / 2))
            return PixelRect(x: x, y: r.y + 55, width: w, height: 21)
        }
        let x = r.x + (view == .noIcon ? 0 : 20)
        return PixelRect(x: x, y: r.y - 1, width: min(max(filePaneRect.maxX - x - 12, 40), max(150, wanted)), height: r.height)
    }

    private func drawItem(_ item: ItemLook, _ r: PixelRect) {
        let opacity = item.isFaded ? 0.45 : 1
        let color = item.isSelected ? PixelColor.white : PixelColor.black
        switch item.view {
        case .largeIcon:
            if item.isDropTarget { canvas.band(PixelRect(x: r.x + 2, y: r.y + 1, width: r.width - 4, height: r.height - 2), selection) }
            canvas.icon(item.icon, x: r.x + (r.width - 48) / 2, y: r.y + 4, size: item.view.iconSize, opacity: opacity)
            if item.isLink { linkMark(x: r.x + (r.width - 48) / 2, y: r.y + 40) }
            if item.isRenamed { return }
            let lines = TextLayout.wrap(item.name, width: r.width - 8, size: FileCanvas.fontSize, lines: 2)
            if item.isSelected {
                let w = (lines.map(canvas.textWidth).max() ?? 0) + 8
                canvas.fill(PixelRect(x: r.x + (r.width - w) / 2, y: r.y + 55, width: w, height: lines.count * 14 + 3), selection)
            }
            for (i, line) in lines.enumerated() {
                canvas.centeredText(line, in: PixelRect(x: r.x, y: r.y + 56 + i * 14, width: r.width, height: 14), color)
            }
        case .smallIcon, .noIcon, .attributes:
            let bar = PixelRect(x: r.x, y: r.y, width: r.width - 2, height: r.height - 1)
            if item.isSelected { canvas.fill(bar, selection) }
            if item.isDropTarget { canvas.band(bar, selection) }
            var tx = r.x + 4
            if item.view != .noIcon {
                canvas.icon(item.icon, x: r.x + 3, y: r.y + (r.height - 16) / 2, size: item.view.iconSize, opacity: opacity)
                if item.isLink { linkMark(x: r.x + 3, y: r.y + r.height - 9) }
                tx = r.x + 24
            }
            if item.isRenamed { return }
            let text = item.details.map { AttributeFormatter.line($0) } ?? item.name
            canvas.text(fit(text, r.width - (tx - r.x) - 6), x: tx, baseline: r.y + r.height / 2 + 4, color)
        }
    }

    private func linkMark(x: Int, y: Int) {
        canvas.triangle([(x, y + 8), (x + 8, y + 8), (x, y)], PixelColor(0x2040A0))
    }

    /// The white box of the location.
    private func drawField(_ r: PixelRect) {
        canvas.fill(r, PixelColor.white)
        canvas.bevel(r, base: PixelColor.white, raised: false, thickness: 1)
    }

    private func drawToolbarIcon(_ id: String, centerX cx: Int, y: Int) {
        let ink = PixelColor(0x303030)
        switch id {
        case "back":
            canvas.triangle([(cx - 7, y + 9), (cx + 1, y + 3), (cx + 1, y + 15)], ink)
            canvas.line(cx, y + 9, cx + 7, y + 9, ink)
        case "up":
            canvas.triangle([(cx, y + 3), (cx - 7, y + 11), (cx + 7, y + 11)], ink)
            canvas.line(cx, y + 10, cx, y + 16, ink)
        case "forward":
            canvas.triangle([(cx + 7, y + 9), (cx - 1, y + 3), (cx - 1, y + 15)], ink)
            canvas.line(cx - 7, y + 9, cx, y + 9, ink)
        case "reread":
            canvas.line(cx - 6, y + 6, cx + 3, y + 4, ink)
            canvas.line(cx + 3, y + 4, cx + 7, y + 9, ink)
            canvas.line(cx + 7, y + 9, cx + 5, y + 14, ink)
            canvas.line(cx + 5, y + 14, cx - 3, y + 15, ink)
            canvas.triangle([(cx + 7, y + 9), (cx + 2, y + 7), (cx + 3, y + 12)], ink)
        case "home":
            canvas.line(cx - 8, y + 10, cx, y + 3, ink)
            canvas.line(cx, y + 3, cx + 8, y + 10, ink)
            canvas.line(cx - 6, y + 9, cx - 6, y + 16, ink)
            canvas.line(cx + 6, y + 9, cx + 6, y + 16, ink)
            canvas.line(cx - 6, y + 16, cx + 6, y + 16, ink)
            canvas.fill(PixelRect(x: cx - 2, y: y + 11, width: 4, height: 5), ink)
        case "view-icon":
            for dx in [-5, 2] { for dy in [5, 12] { canvas.fill(PixelRect(x: cx + dx, y: y + dy, width: 5, height: 5), ink) } }
        case "view-brief":
            for dy in [5, 10, 15] {
                canvas.fill(PixelRect(x: cx - 7, y: y + dy, width: 3, height: 3), ink)
                canvas.line(cx - 2, y + dy + 1, cx + 7, y + dy + 1, ink)
            }
        case "view-detailed":
            canvas.bevel(PixelRect(x: cx - 8, y: y + 4, width: 16, height: 13), base: PixelColor(0xF5F5F5), raised: true, thickness: 1)
            canvas.line(cx - 7, y + 8, cx + 7, y + 8, ink)
            canvas.line(cx - 7, y + 12, cx + 7, y + 12, ink)
            canvas.line(cx - 2, y + 5, cx - 2, y + 16, ink)
        default:
            canvas.bevel(PixelRect(x: cx - 7, y: y + 4, width: 14, height: 13), base: PixelColor(0xF5F5F5), raised: true, thickness: 1)
            canvas.line(cx - 4, y + 13, cx + 4, y + 6, ink)
            canvas.line(cx - 4, y + 13, cx + 1, y + 16, ink)
        }
    }

    private func drawTreeRow(_ label: String, depth: Int, current: Bool, expanded: Bool, in rect: PixelRect) {
        if current { canvas.fill(rect, selection) }
        let twisty = treeTwisty(rect, depth: depth)
        let ink = current ? PixelColor.white : PixelColor(0x303030)
        if expanded {
            canvas.triangle([(twisty.x + 2, twisty.y + 3), (twisty.x + 10, twisty.y + 3), (twisty.x + 6, twisty.y + 9)], ink)
        } else {
            canvas.triangle([(twisty.x + 3, twisty.y + 2), (twisty.x + 3, twisty.y + 10), (twisty.x + 9, twisty.y + 6)], ink)
        }
        let labelX = twisty.maxX + 2
        canvas.text(fit(label, max(0, rect.width - labelX - 4)), x: labelX, baseline: rect.y + 14,
                    current ? PixelColor.white : PixelColor.black)
    }

    private func drawShowAll(_ on: Bool, in r: PixelRect) {
        let check = PixelRect(x: r.x + 4, y: r.y + 3, width: 13, height: 13)
        canvas.fill(check, PixelColor.white)
        canvas.bevel(check, base: PixelColor.white, raised: false, thickness: 1)
        if on {
            canvas.line(check.x + 2, check.y + 7, check.x + 5, check.y + 10, PixelColor.black)
            canvas.line(check.x + 5, check.y + 10, check.x + 11, check.y + 3, PixelColor.black)
        }
        canvas.text(Self.showAllLabel, x: check.maxX + 5, baseline: r.maxY - 4, PixelColor.black)
    }
}
