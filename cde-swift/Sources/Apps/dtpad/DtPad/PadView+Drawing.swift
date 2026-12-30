import CDEGeometry
import MotifGraphics
import MotifTheme

extension PadView {
    // MARK: - Рисуване

    /// Paints the parts of the window that do not look as they did.
    func redraw() {
        needsRedraw = false
        let shift = SceneShift(textRect, by: (paintedTopLine - topLine) * lineH)
        paintedTopLine = topLine
        let damage = scene.update(to: padParts(), in: PixelRect(x: 0, y: 0, width: width, height: height), moving: shift,
                                  isUniform: { $0 == .paper })
        guard !damage.isEmpty else { return }
        if let shift = damage.shift { canvas.move(shift) }
        scene.forEachPart(in: damage.rects) { part, areas in
            canvas.clipped(to: areas) { draw(part.look, in: part.frame) }
        }
        canvas.present(damage.presented)
    }

    private func draw(_ look: PadLook, in r: PixelRect) {
        switch look {
        case .paper: canvas.fill(r, Palette.paper)
        case .row(let cells, let selected): drawRow(cells, selected, in: r)
        case .caret, .barCaret: canvas.fill(r, Palette.text)
        case .blockCaret(let character):
            canvas.fill(r, Palette.blockCaret)
            if let character { canvas.textCells([character], x: r.x, baseline: r.y + canvas.fontAscent, PixelColor.white) }
        case .scrollTrack: canvas.fill(r, chrome.darker.scaled(1.4))
        case .scrollThumb:
            canvas.fill(r, chrome)
            canvas.bevel(r, base: chrome, raised: true, thickness: 1)
        case .bar:
            canvas.fill(r, chrome)
            canvas.line(0, r.y, r.width, r.y, chrome.lighter)
        case .barText(let text, let isError):
            canvas.text(text, x: 6, baseline: r.maxY - 6, isError ? Palette.error : Palette.text)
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

    private func drawRow(_ cells: [UInt16], _ selected: Range<Int>?, in r: PixelRect) {
        let baseline = r.y + canvas.fontAscent
        if let selected {
            let left = max(0, pad + selected.lowerBound * charW), right = min(r.width, pad + selected.upperBound * charW)
            canvas.fill(PixelRect(x: left, y: r.y, width: max(0, right - left), height: r.height), Palette.selection)
        }
        canvas.textCells(cells, x: pad, baseline: baseline, Palette.text)
        if let selected {
            let from = max(0, selected.lowerBound), to = min(cells.count, selected.upperBound)
            if from < to {
                canvas.textCells(Array(cells[from..<to]), x: pad + from * charW, baseline: baseline, PixelColor.white)
            }
        }
    }

    private func drawItem(_ item: ItemLook, in r: PixelRect) {
        if item.hasSeparator { canvas.line(r.x + 2, r.y, r.maxX - 2, r.y, chrome.darker) }
        if item.isHovered { canvas.fill(r, Palette.activeItem) }
        let color = !item.isEnabled ? chrome.darker : item.isHovered ? PixelColor.white : Palette.text
        let baseline = r.maxY - 6
        if item.isChecked { canvas.text("*", x: r.x + 6, baseline: baseline, color) }
        canvas.text(item.label, x: r.x + 18, baseline: baseline, color)
        if !item.shortcut.isEmpty {
            canvas.text(item.shortcut, x: r.maxX - canvas.textWidth(item.shortcut) - 6, baseline: baseline, color)
        }
    }
}
