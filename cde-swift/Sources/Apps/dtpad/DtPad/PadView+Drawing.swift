import MotifGraphics

extension PadView {
    // MARK: - Рисуване

    /// Paints the parts of the window that do not look as they did.
    func redraw() {
        needsRedraw = false
        let damage = scene.update(to: padParts(), in: Rect(x: 0, y: 0, width: width, height: height))
        guard !damage.isEmpty else { return }
        scene.forEachPart(in: damage) { part, areas in
            canvas.clipped(to: areas) { draw(part.look, in: part.frame) }
        }
        canvas.present(damage)
    }

    private func draw(_ look: PadLook, in r: Rect) {
        switch look {
        case .paper: canvas.fill(r, paper)
        case .row(let bytes, let selected): drawRow(bytes, selected, in: r)
        case .caret, .barCaret: canvas.fill(r, Palette.text)
        case .blockCaret(let character):
            canvas.fill(r, RGB(0x303030))
            if let character { canvas.textBytes([character], x: r.x, baseline: r.y + canvas.fontAscent, RGB(0xFFFFFF)) }
        case .scrollTrack: canvas.fill(r, chrome.darker.scaled(1.4))
        case .scrollThumb:
            canvas.fill(r, chrome)
            canvas.bevel(r, base: chrome, raised: true, thickness: 1)
        case .bar:
            canvas.fill(r, chrome)
            canvas.line(0, r.y, r.width, r.y, chrome.lighter)
        case .barText(let text, let isError):
            canvas.text(text, x: 6, baseline: r.maxY - 6, isError ? RGB(0x900000) : Palette.text)
        case .menuBar:
            canvas.fill(r, chrome)
            canvas.line(0, r.maxY - 1, r.width, r.maxY - 1, chrome.darker)
        case .menuTitle(let title, let isOpen):
            if isOpen { canvas.bevel(r, base: chrome, raised: false, thickness: 1) }
            canvas.centeredText(title, in: r, Palette.text)
        case .menuBox:
            canvas.fill(r, chrome)
            canvas.bevel(r, base: chrome, raised: true, thickness: 2)
        case .menuItem(let item): drawItem(item, in: r)
        }
    }

    private func drawRow(_ bytes: [CChar], _ selected: Range<Int>?, in r: Rect) {
        let baseline = r.y + canvas.fontAscent
        if let selected {
            let left = max(0, pad + selected.lowerBound * charW), right = min(r.width, pad + selected.upperBound * charW)
            canvas.fill(Rect(x: left, y: r.y, width: max(0, right - left), height: r.height), selBG)
        }
        canvas.textBytes(bytes, x: pad, baseline: baseline, Palette.text)
        if let selected {
            let from = max(0, selected.lowerBound), to = min(bytes.count, selected.upperBound)
            if from < to {
                canvas.textBytes(Array(bytes[from..<to]), x: pad + from * charW, baseline: baseline, RGB(0xFFFFFF))
            }
        }
    }

    private func drawItem(_ item: ItemLook, in r: Rect) {
        if item.hasSeparator { canvas.line(r.x + 2, r.y, r.maxX - 2, r.y, chrome.darker) }
        if item.isHovered { canvas.fill(r, RGB(0x7A8BB5)) }
        let color = !item.isEnabled ? chrome.darker : item.isHovered ? RGB(0xFFFFFF) : Palette.text
        let baseline = r.maxY - 6
        if item.isChecked { canvas.text("*", x: r.x + 6, baseline: baseline, color) }
        canvas.text(item.label, x: r.x + 18, baseline: baseline, color)
        if !item.shortcut.isEmpty {
            canvas.text(item.shortcut, x: r.maxX - canvas.textWidth(item.shortcut) - 6, baseline: baseline, color)
        }
    }
}
