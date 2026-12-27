import CX11
import MotifX11
import DtPadCore
import Foundation

extension PadView {
    // MARK: - Рисуване

    func redraw() {
        needsRedraw = false
        canvas.fill(Rect(x: 0, y: 0, width: width, height: height), paper)
        drawText()
        drawScrollbar()
        drawBar()
        drawMenuBar()
        if openMenu != nil { drawDropdown() }
        canvas.present()
    }

    private func latin1(_ line: VisualLine) -> (bytes: [CChar], cols: [Int]) {
        var bytes: [CChar] = [], cols: [Int] = [0]
        var col = 0
        for i in line.start..<line.end {
            let s = doc.scalars[i]
            if s == "\t" { let w = 8 - col % 8; bytes += Array(repeating: 32, count: w); col += w }
            else { bytes.append(s.value < 256 && s.value >= 32 ? CChar(bitPattern: UInt8(s.value)) : 63); col += 1 }
            cols.append(col)
        }
        return (bytes, cols)
    }

    private func drawText() {
        let l = layout
        let sel = doc.selection
        for r in 0..<rows {
            let idx = topLine + r
            guard idx < l.lines.count else { break }
            let line = l.lines[idx]
            let y = textRect.y + r * lineH
            let (bytes, cols) = latin1(line)
            let skip = min(leftCol, bytes.count)
            let baseX = pad - leftCol * charW

            if let s = sel, s.upperBound > line.start, s.lowerBound <= line.end {
                let lo = max(s.lowerBound, line.start) - line.start
                let hi = min(s.upperBound, line.end) - line.start
                let nlSelected = !line.soft && s.upperBound > line.end        // селекцията обхваща и новия ред
                if hi > lo || nlSelected {
                    let x1 = max(0, baseX + cols[lo] * charW)
                    var x2 = baseX + cols[hi] * charW
                    if nlSelected { x2 += charW }
                    canvas.fill(Rect(x: x1, y: y, width: max(0, min(x2, textRect.width) - x1), height: lineH), selBG)
                }
            }
            canvas.textBytes(Array(bytes[skip...]), x: pad, baseline: y + canvas.fontAscent, Palette.text)
            if let s = sel, s.upperBound > line.start, s.lowerBound < line.end {
                let lo = max(s.lowerBound, line.start) - line.start
                let hi = min(s.upperBound, line.end) - line.start
                let from = max(cols[lo], skip), to = max(from, cols[hi])
                if to > from, from < bytes.count {
                    canvas.textBytes(Array(bytes[from..<min(to, bytes.count)]), x: baseX + from * charW,
                                     baseline: y + canvas.fontAscent, RGB(0xFFFFFF))
                }
            }
        }
        // курсор
        if case .edit = mode, openMenu == nil {
            let i = l.index(of: doc.cursor)
            if i >= topLine, i < topLine + rows {
                let line = l.lines[i]
                let col = displayColumn(line.start, doc.cursor) - leftCol
                let x = pad + col * charW, y = textRect.y + (i - topLine) * lineH
                if caretOn {
                    if doc.overstrike { canvas.fill(Rect(x: x, y: y, width: charW, height: lineH), RGB(0x303030)) }
                    else { canvas.fill(Rect(x: x, y: y, width: 2, height: lineH), Palette.text) }
                    if doc.overstrike, doc.cursor < doc.count, doc.scalars[doc.cursor] != "\n" {
                        let s = doc.scalars[doc.cursor]
                        canvas.textBytes([s.value < 256 && s.value >= 32 ? CChar(bitPattern: UInt8(s.value)) : 63], x: x,
                                         baseline: y + canvas.fontAscent, RGB(0xFFFFFF))
                    }
                }
            }
        }
    }

    private func drawScrollbar() {
        let track = Rect(x: width - sbW, y: menuH, width: sbW, height: textRect.height)
        canvas.fill(track, chrome.darker.scaled(1.4))
        let total = layout.lines.count
        guard total > rows else { return }
        let th = max(16, track.height * rows / total)
        let ty = track.y + (track.height - th) * topLine / max(1, total - rows)
        let thumb = Rect(x: track.x, y: ty, width: sbW, height: th)
        canvas.fill(thumb, chrome)
        canvas.bevel(thumb, base: chrome, raised: true, thickness: 1)
    }

    private func drawBar() {
        let bar = Rect(x: 0, y: height - barH, width: width, height: barH)
        canvas.fill(bar, chrome)
        canvas.line(0, bar.y, width, bar.y, chrome.lighter)
        let base = bar.y + barH - 6
        switch mode {
        case .input(let label, let text, let cur, _):
            let s = label + String(text)
            canvas.text(s, x: 6, baseline: base, Palette.text)
            if caretOn { canvas.fill(Rect(x: 6 + canvas.textWidth(label + String(text.prefix(cur))), y: bar.y + 3, width: 1, height: barH - 6), Palette.text) }
        case .confirm(let label, _, _):
            canvas.text(label, x: 6, baseline: base, Palette.text)
        case .edit:
            if let m = message {
                canvas.text(m.text, x: 6, baseline: base, m.error ? RGB(0x900000) : Palette.text)
            } else if session.options.statusLine {
                let lc = doc.lineAndColumn(doc.cursor)
                var s = "Line: \(lc.line)  Column: \(lc.column)"
                if doc.modified { s += "  [Modified]" }
                if doc.overstrike { s += "  [Overstrike]" }
                if !session.statusMessage.isEmpty { s += "  " + session.statusMessage }
                canvas.text(s, x: 6, baseline: base, Palette.text)
            }
        }
    }

    private func drawMenuBar() {
        canvas.fill(Rect(x: 0, y: 0, width: width, height: menuH), chrome)
        canvas.line(0, menuH - 1, width, menuH - 1, chrome.darker)
        menuRects = []
        var x = 4
        for (i, m) in menus.enumerated() {
            let w = canvas.textWidth(m.title) + 16
            let r = Rect(x: x, y: 1, width: w, height: menuH - 2)
            if openMenu == i { canvas.bevel(r, base: chrome, raised: false, thickness: 1) }
            canvas.centeredText(m.title, in: r, Palette.text)
            menuRects.append(r)
            x += w + 2
        }
    }

    private func isEnabled(_ id: String) -> Bool {
        let editable = !session.options.viewOnly
        switch id {
        case "undo": return editable && doc.canUndo
        case "redo": return editable && doc.canRedo
        case "cut", "clear", "delete": return editable && doc.hasSelection
        case "copy": return doc.hasSelection
        case "paste", "include", "change", "changeall", "paragraph", "formatall": return editable
        default: return true
        }
    }

    private func checked(_ id: String) -> Bool {
        switch id {
        case "wrap": return session.options.wrapToFit
        case "overstrike": return doc.overstrike
        case "statusline": return session.options.statusLine
        default: return false
        }
    }

    private func drawDropdown() {
        guard let m = openMenu else { return }
        let items = menus[m].items
        let w = (items.map { canvas.textWidth($0.label + "    " + $0.shortcut) }.max() ?? 80) + 40
        let rowH = 20
        let x = menuRects[m].x
        let box = Rect(x: x, y: menuH, width: w, height: items.count * rowH + 4)
        canvas.fill(box, chrome)
        canvas.bevel(box, base: chrome, raised: true, thickness: 2)
        itemRects = []
        for (i, it) in items.enumerated() {
            let r = Rect(x: box.x + 2, y: box.y + 2 + i * rowH, width: box.width - 4, height: rowH)
            if it.separator && i > 0 { canvas.line(r.x + 2, r.y, r.maxX - 2, r.y, chrome.darker) }
            let on = isEnabled(it.id)
            if hoverItem == i && on { canvas.fill(r, RGB(0x7A8BB5)) }
            let color = !on ? chrome.darker : (hoverItem == i ? RGB(0xFFFFFF) : Palette.text)
            if checked(it.id) { canvas.text("*", x: r.x + 6, baseline: r.y + rowH - 6, color) }
            canvas.text(it.label, x: r.x + 18, baseline: r.y + rowH - 6, color)
            if !it.shortcut.isEmpty { canvas.text(it.shortcut, x: r.maxX - canvas.textWidth(it.shortcut) - 6, baseline: r.y + rowH - 6, color) }
            if on { itemRects.append((r, it)) }
        }
    }
}
