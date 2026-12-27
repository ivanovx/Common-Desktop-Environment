import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

extension FileView {
    // MARK: - Разположение на елементите

    var contentRect: Rect {
        Rect(x: 0, y: menuH + toolbarH + pathH, width: width,
             height: max(1, height - menuH - toolbarH - pathH - statusH))
    }

    var treeWidth: Int { max(0, min(width - 1, min(220, max(130, width / 4)))) }

    var filePaneRect: Rect {
        let x = min(width, treeWidth + 4)
        return Rect(x: x, y: contentRect.y, width: max(1, width - x), height: contentRect.height)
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
    private var contentHeight: Int { ((entries.count + columns - 1) / columns) * cell.h + 8 }

    func clampScroll() {
        scroll = max(0, min(scroll, max(0, contentHeight - contentRect.height)))
    }

    func itemRect(_ i: Int) -> Rect {
        let c = cell, col = i % columns, row = i / columns
        return Rect(x: filePaneRect.x + 5 + col * c.w, y: contentRect.y + 4 + row * c.h - scroll, width: c.w, height: c.h)
    }

    func itemIndex(atX x: Int, y: Int) -> Int? {
        guard filePaneRect.contains(x, y) else { return nil }
        for i in entries.indices { let r = itemRect(i); if r.contains(x, y) { return i } }
        return nil
    }

    // MARK: - Рисуване

    func redraw() {
        needsRedraw = false
        canvas.begin()
        canvas.fill(Rect(x: 0, y: 0, width: width, height: height), area)

        // The file pane is kept white while the surrounding controls use classic gray chrome.
        canvas.clipped(filePaneRect) {
            for i in entries.indices {
                let r = itemRect(i)
                if r.maxY < contentRect.y || r.y > contentRect.maxY { continue }
                drawItem(entries[i], r)
            }
            if case .band(let x, let y, _) = press { canvas.band(bandRect(x, y), selection) }
            if let rename, let r = renameRect(rename.name, rename.editor), let cairo = canvas.cairo {
                RenameField.paint(cairo, rename.editor, in: PixelRect(x: r.x, y: r.y, width: r.width, height: r.height))
            }
        }
        drawTree()
        drawScrollbar()
        drawMenuBar()
        drawToolbar()
        drawPathBar()
        drawStatus()
        canvas.present()
    }

    private func fit(_ s: String, _ maxW: Int) -> String { TextLayout.fit(s, width: maxW, size: XCanvas.fontSize) }

    func renameRect(_ name: String, _ editor: TextEditor) -> Rect? {
        guard let index = entries.firstIndex(where: { $0.name == name }) else { return nil }
        let r = itemRect(index)
        let wanted = Int(TextLayout.width(editor.text, size: 11)) + 18
        if view == .largeIcon {
            let w = min(filePaneRect.width - 4, min(260, max(r.width - 6, wanted)))
            let x = max(filePaneRect.x + 2, min(filePaneRect.maxX - w - 2, r.x + (r.width - w) / 2))
            return Rect(x: x, y: r.y + 55, width: w, height: 21)
        }
        let x = r.x + (view == .noIcon ? 0 : 20)
        return Rect(x: x, y: r.y - 1, width: min(max(filePaneRect.maxX - x - 12, 40), max(150, wanted)), height: r.height)
    }

    private func drawItem(_ e: FileEntry, _ r: Rect) {
        let isSel = selected.contains(e.name)
        let opacity = context.clipboard.isCut(e.path) && e.name != ".." ? 0.45 : 1
        let white = RGB(0xFFFFFF)
        let key = e.name == ".." ? "go-up|folder" : FileIcon.key(for: e, home: actions.home)
        switch view {
        case .largeIcon:
            if dropHighlight == e.name { canvas.band(Rect(x: r.x + 2, y: r.y + 1, width: r.width - 4, height: r.height - 2), selection) }
            canvas.icon(key, x: r.x + (r.width - 48) / 2, y: r.y + 4, size: 48, opacity: opacity)
            if e.isSymlink { linkMark(x: r.x + (r.width - 48) / 2, y: r.y + 40) }
            if rename?.name == e.name { return }
            let lines = TextLayout.wrap(e.name, width: r.width - 8, size: XCanvas.fontSize, lines: 2)
            if isSel {
                let w = (lines.map(canvas.textWidth).max() ?? 0) + 8
                canvas.fill(Rect(x: r.x + (r.width - w) / 2, y: r.y + 55, width: w, height: lines.count * 14 + 3), selection)
            }
            for (i, line) in lines.enumerated() {
                canvas.centeredText(line, in: Rect(x: r.x, y: r.y + 56 + i * 14, width: r.width, height: 14),
                                    isSel ? white : Palette.text)
            }
        case .smallIcon, .noIcon, .attributes:
            if isSel { canvas.fill(Rect(x: r.x, y: r.y, width: r.width - 2, height: r.height - 1), selection) }
            if dropHighlight == e.name { canvas.band(Rect(x: r.x, y: r.y, width: r.width - 2, height: r.height - 1), selection) }
            var tx = r.x + 4
            if view != .noIcon {
                canvas.icon(key, x: r.x + 3, y: r.y + (r.height - 16) / 2, size: 16, opacity: opacity)
                if e.isSymlink { linkMark(x: r.x + 3, y: r.y + r.height - 9) }
                tx = r.x + 24
            }
            if rename?.name == e.name { return }
            let text = view == .attributes ? AttributeFormatter.line(e) : e.name
            canvas.text(fit(text, r.width - (tx - r.x) - 6), x: tx, baseline: r.y + r.height / 2 + 4,
                        isSel ? white : Palette.text)
        }
    }

    private func linkMark(x: Int, y: Int) {
        canvas.triangle([(x, y + 8), (x + 8, y + 8), (x, y)], RGB(0x2040A0))
    }

    private func drawScrollbar() {
        let total = contentHeight, vis = contentRect.height
        guard total > vis else { return }
        let track = Rect(x: width - 10, y: contentRect.y, width: 10, height: vis)
        canvas.fill(track, chrome.darker.scaled(1.3))
        let th = max(16, vis * vis / total)
        let ty = track.y + (vis - th) * scroll / max(1, total - vis)
        canvas.fill(Rect(x: track.x, y: ty, width: 10, height: th), chrome)
        canvas.bevel(Rect(x: track.x, y: ty, width: 10, height: th), base: chrome, raised: true, thickness: 1)
    }

    private func drawMenuBar() {
        canvas.fill(Rect(x: 0, y: 0, width: width, height: menuH), chrome)
        menuButtons = []
        var x = 4
        for (id, label) in [("file", "File"), ("edit", "Edit"), ("layout", "Layout"),
                            ("commands", "Commands"), ("help", "Help")] {
            let rect = Rect(x: x, y: 1, width: canvas.textWidth(label) + 18, height: menuH - 2)
            if activeMenu == id {
                canvas.fill(rect, chrome)
                canvas.bevel(rect, base: chrome, raised: false, thickness: 1)
            }
            canvas.centeredText(label, in: rect, Palette.text)
            menuButtons.append(Button(id: id, label: label, rect: rect))
            x = rect.maxX + 2
        }
        canvas.line(0, menuH - 1, width, menuH - 1, chrome.darker)
    }

    private func drawToolbar() {
        let barY = menuH
        canvas.fill(Rect(x: 0, y: barY, width: width, height: toolbarH), chrome)
        let items = [("back", "Back"), ("up", "Up"), ("forward", "Forward"),
                     ("reread", "Rescan"), ("home", "Home"), ("view-icon", "Icon"),
                     ("view-brief", "Brief"), ("view-detailed", "Detailed"), ("view-custom", "Custom")]
        buttons = []
        var x = 3
        for (id, label) in items where x < width {
            let r = Rect(x: x, y: barY + 2, width: min(58, width - x), height: toolbarH - 4)
            let isSelectedView = (id == "view-icon" && view == .largeIcon)
                || (id == "view-brief" && view == .smallIcon)
                || (id == "view-detailed" && view == .attributes)
                || (id == "view-custom" && view == .noIcon)
            canvas.fill(r, chrome)
            canvas.bevel(r, base: chrome, raised: !isSelectedView, thickness: 1)
            drawToolbarIcon(id, centerX: r.x + r.width / 2, y: r.y + 3)
            canvas.centeredText(label, in: Rect(x: r.x, y: r.maxY - 16, width: r.width, height: 13), Palette.text)
            buttons.append(Button(id: id, label: label, rect: r))
            x += r.width + 2
        }
        canvas.line(0, barY + toolbarH - 1, width, barY + toolbarH - 1, chrome.darker)
    }

    private func drawToolbarIcon(_ id: String, centerX cx: Int, y: Int) {
        let ink = RGB(0x303030)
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
            canvas.fill(Rect(x: cx - 2, y: y + 11, width: 4, height: 5), ink)
        case "view-icon":
            for dx in [-5, 2] { for dy in [5, 12] { canvas.fill(Rect(x: cx + dx, y: y + dy, width: 5, height: 5), ink) } }
        case "view-brief":
            for dy in [5, 10, 15] {
                canvas.fill(Rect(x: cx - 7, y: y + dy, width: 3, height: 3), ink)
                canvas.line(cx - 2, y + dy + 1, cx + 7, y + dy + 1, ink)
            }
        case "view-detailed":
            canvas.bevel(Rect(x: cx - 8, y: y + 4, width: 16, height: 13), base: RGB(0xF5F5F5), raised: true, thickness: 1)
            canvas.line(cx - 7, y + 8, cx + 7, y + 8, ink)
            canvas.line(cx - 7, y + 12, cx + 7, y + 12, ink)
            canvas.line(cx - 2, y + 5, cx - 2, y + 16, ink)
        default:
            canvas.bevel(Rect(x: cx - 7, y: y + 4, width: 14, height: 13), base: RGB(0xF5F5F5), raised: true, thickness: 1)
            canvas.line(cx - 4, y + 13, cx + 4, y + 6, ink)
            canvas.line(cx - 4, y + 13, cx + 1, y + 16, ink)
        }
    }

    private func drawTree() {
        let pane = Rect(x: 0, y: contentRect.y, width: treeWidth, height: contentRect.height)
        canvas.fill(pane, treeBackground)
        treeButtons = []
        let components = IconicPath.components(of: currentPath, restrictedRoot: restrictedRoot)
        var rows = components.enumerated().map { index, component in
            TreeRow(path: component.path, label: component.label, depth: index,
                    current: index == components.count - 1,
                    expanded: index < components.count - 1 || treeExpanded)
        }
        if treeExpanded {
            rows += entries.filter { $0.isDirectory && $0.name != ".." }.map {
                TreeRow(path: $0.path, label: $0.name, depth: components.count, current: false, expanded: false)
            }
        }
        treeScroll = max(0, min(treeScroll, max(0, rows.count * treeRowH - pane.height)))
        for (index, row) in rows.enumerated() {
            let rect = Rect(x: 0, y: pane.y + index * treeRowH - treeScroll, width: pane.width, height: treeRowH)
            guard rect.maxY > pane.y, rect.y < pane.maxY else { continue }
            if row.current { canvas.fill(rect, selection) }
            let twisty = Rect(x: 3 + row.depth * 12, y: rect.y + 4, width: 12, height: 12)
            if row.expanded {
                canvas.triangle([(twisty.x + 2, twisty.y + 3), (twisty.x + 10, twisty.y + 3), (twisty.x + 6, twisty.y + 9)],
                               row.current ? RGB(0xFFFFFF) : RGB(0x303030))
            } else {
                canvas.triangle([(twisty.x + 3, twisty.y + 2), (twisty.x + 3, twisty.y + 10), (twisty.x + 9, twisty.y + 6)],
                               row.current ? RGB(0xFFFFFF) : RGB(0x303030))
            }
            let labelX = twisty.maxX + 2
            canvas.text(fit(row.label, max(0, pane.width - labelX - 4)), x: labelX, baseline: rect.y + 14,
                        row.current ? RGB(0xFFFFFF) : Palette.text)
            treeButtons.append((rect, row.path, twisty, row.current))
        }
        canvas.line(pane.maxX, pane.y, pane.maxX, pane.maxY, chrome.darker)
        canvas.line(pane.maxX + 1, pane.y, pane.maxX + 1, pane.maxY, chrome.lighter)
    }

    private func drawPathBar() {
        let barY = menuH + toolbarH
        let bar = Rect(x: 0, y: barY, width: width, height: pathH)
        canvas.fill(bar, chrome)
        canvas.text("Location:", x: 7, baseline: barY + 18, Palette.text)
        locationRect = Rect(x: 70, y: barY + 3, width: max(1, width - 76), height: pathH - 6)
        canvas.fill(locationRect, RGB(0xFFFFFF))
        canvas.bevel(locationRect, base: RGB(0xFFFFFF), raised: false, thickness: 1)
        if locationEditing, let cairo = canvas.cairo {
            RenameField.paint(cairo, location, in: PixelRect(x: locationRect.x, y: locationRect.y,
                                                             width: locationRect.width, height: locationRect.height))
        } else {
            canvas.text(fit(currentPath, locationRect.width - 10), x: locationRect.x + 5, baseline: locationRect.y + 14,
                        Palette.text)
        }
        canvas.line(0, bar.maxY - 1, width, bar.maxY - 1, chrome.darker)
    }

    private func drawStatus() {
        let bar = Rect(x: 0, y: height - statusH, width: width, height: statusH)
        canvas.fill(bar, chrome)
        canvas.line(0, bar.y, width, bar.y, chrome.lighter)
        let count = entries.filter { $0.name != ".." }.count
        let base = "\(count) items" + (selected.isEmpty ? "" : ", \(selected.count) selected")
        let label = "Show all files"
        let checkboxWidth = canvas.textWidth(label) + 28
        showAllRect = Rect(x: max(0, width - checkboxWidth - 8), y: bar.y + 2, width: checkboxWidth, height: statusH - 4)
        let check = Rect(x: showAllRect.x + 4, y: showAllRect.y + 3, width: 13, height: 13)
        canvas.fill(check, RGB(0xFFFFFF))
        canvas.bevel(check, base: RGB(0xFFFFFF), raised: false, thickness: 1)
        if filter.showHidden {
            canvas.line(check.x + 2, check.y + 7, check.x + 5, check.y + 10, Palette.text)
            canvas.line(check.x + 5, check.y + 10, check.x + 11, check.y + 3, Palette.text)
        }
        canvas.text(label, x: check.maxX + 5, baseline: bar.y + statusH - 6, Palette.text)
        canvas.text(fit(status.isEmpty ? base : status, showAllRect.x - 12), x: 6,
                    baseline: bar.y + statusH - 6, Palette.text)
    }
}
