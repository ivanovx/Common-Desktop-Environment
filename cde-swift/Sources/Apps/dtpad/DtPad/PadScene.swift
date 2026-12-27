import DtPadCore
import MotifGraphics

/// How one part of the editor window looks: everything that its painting
/// depends on. See `PaintedScene`.
enum PadLook: Hashable {
    case paper
    /// The visible characters of a line, and the selected ones among them
    /// (from -1, a selection that starts further left, to one past the last).
    case row([CChar], selected: Range<Int>?)
    case caret
    /// The caret when typing replaces: a block with the character in it.
    case blockCaret(CChar?)
    case scrollTrack
    case scrollThumb
    case bar
    case barText(String, isError: Bool)
    case barCaret
    case menuBar
    case menuTitle(String, isOpen: Bool)
    case menuBox
    case menuItem(ItemLook)
}

/// A row of the open menu.
struct ItemLook: Hashable {
    var label: String
    var shortcut: String
    var hasSeparator: Bool
    var isEnabled: Bool
    var isHovered: Bool
    var isChecked: Bool
}

typealias PadPart = ScenePart<PadLook>

extension PadView {
    /// The whole window as it should look now, from the back to the front.
    /// Records where the menus and their items are.
    func padParts() -> [PadPart] {
        var parts = [PadPart(Rect(x: 0, y: 0, width: width, height: height), .paper)]
        addRows(to: &parts)
        if caretOn, case .edit = mode, openMenu == nil { addCaret(to: &parts) }
        addScrollbar(to: &parts)
        addBar(to: &parts)
        addMenuBar(to: &parts)
        if let openMenu { addDropdown(openMenu, to: &parts) }
        return parts
    }

    // MARK: - Text

    private func addRows(to parts: inout [PadPart]) {
        let lines = layout.lines, selection = doc.selection
        for index in topLine..<max(topLine, min(topLine + rows, lines.count)) {
            let frame = Rect(x: 0, y: textRect.y + (index - topLine) * lineH, width: textRect.width, height: lineH)
            parts.append(PadPart(frame, rowLook(lines[index], selection)))
        }
    }

    /// Reads the line only as far as it is visible: it can be the whole file.
    private func rowLook(_ line: VisualLine, _ selection: Range<Int>?) -> PadLook {
        let end = leftCol + textColumns + 2
        var bytes: [CChar] = []
        var column = 0
        // Columns between which the selection lies; past the edge when not reached.
        var from = end + 1, to = end + 1
        for index in line.start..<line.end {
            if index == selection?.lowerBound { from = column }
            if index == selection?.upperBound { to = column }
            guard column < end else { break }
            let scalar = doc.scalars[index]
            let width = scalar == "\t" ? 8 - column % 8 : 1
            let byte = scalar == "\t" ? 32 : Self.latin1(scalar)
            for position in column..<column + width where position >= leftCol { bytes.append(byte) }
            column += width
        }
        guard let selection, selection.upperBound > line.start, selection.lowerBound <= line.end else {
            return .row(bytes, selected: nil)
        }
        if selection.lowerBound < line.start { from = 0 }
        if column < end {
            if selection.lowerBound == line.end { from = column }
            if selection.upperBound == line.end { to = column }
            // The selection takes the line end too.
            if selection.upperBound > line.end { to = column + (line.soft ? 0 : 1) }
        }
        let lower = max(-1, from - leftCol), upper = min(textColumns + 3, to - leftCol)
        return .row(bytes, selected: lower < upper ? lower..<upper : nil)
    }

    private static func latin1(_ scalar: Unicode.Scalar) -> CChar {
        scalar.value < 256 && scalar.value >= 32 ? CChar(bitPattern: UInt8(scalar.value)) : 63
    }

    private func addCaret(to parts: inout [PadPart]) {
        let index = layout.index(of: doc.cursor)
        guard index >= topLine, index < topLine + rows else { return }
        let column = displayColumn(layout.lines[index].start, doc.cursor) - leftCol
        let frame = Rect(x: pad + column * charW, y: textRect.y + (index - topLine) * lineH,
                         width: doc.overstrike ? charW : 2, height: lineH)
        var look = PadLook.caret
        if doc.overstrike {
            let under = doc.cursor < doc.count ? doc.scalars[doc.cursor] : "\n"
            look = .blockCaret(under == "\n" ? nil : Self.latin1(under))
        }
        parts.append(PadPart(frame, look, visible: frame.intersection(textRect)))
    }

    private func addScrollbar(to parts: inout [PadPart]) {
        let track = Rect(x: width - sbW, y: menuH, width: sbW, height: textRect.height)
        parts.append(PadPart(track, .scrollTrack))
        let total = layout.lines.count
        guard total > rows else { return }
        let thumb = max(16, track.height * rows / total)
        parts.append(PadPart(Rect(x: track.x, y: track.y + (track.height - thumb) * topLine / max(1, total - rows),
                                  width: sbW, height: thumb), .scrollThumb))
    }

    // MARK: - Status line and menus

    private func addBar(to parts: inout [PadPart]) {
        let bar = Rect(x: 0, y: height - barH, width: width, height: barH)
        parts.append(PadPart(bar, .bar))
        func add(_ text: String, isError: Bool = false) {
            parts.append(PadPart(Rect(x: 0, y: bar.y + 1, width: width, height: barH - 1), .barText(text, isError: isError)))
        }
        switch mode {
        case .input(let label, let text, let cursor, _):
            add(label + String(text))
            if caretOn {
                let x = 6 + canvas.textWidth(label + String(text.prefix(cursor)))
                parts.append(PadPart(Rect(x: x, y: bar.y + 3, width: 1, height: barH - 6), .barCaret))
            }
        case .confirm(let label, _, _):
            add(label)
        case .edit:
            if let message {
                add(message.text, isError: message.error)
            } else if session.options.statusLine {
                let place = doc.lineAndColumn(doc.cursor)
                var text = "Line: \(place.line)  Column: \(place.column)"
                if doc.modified { text += "  [Modified]" }
                if doc.overstrike { text += "  [Overstrike]" }
                if !session.statusMessage.isEmpty { text += "  " + session.statusMessage }
                add(text)
            }
        }
    }

    private func addMenuBar(to parts: inout [PadPart]) {
        parts.append(PadPart(Rect(x: 0, y: 0, width: width, height: menuH), .menuBar))
        menuRects = []
        var x = 4
        for (index, menu) in menus.enumerated() {
            let frame = Rect(x: x, y: 1, width: canvas.textWidth(menu.title) + 16, height: menuH - 2)
            parts.append(PadPart(frame, .menuTitle(menu.title, isOpen: openMenu == index)))
            menuRects.append(frame)
            x = frame.maxX + 2
        }
    }

    private func addDropdown(_ menu: Int, to parts: inout [PadPart]) {
        let items = menus[menu].items
        let width = (items.map { canvas.textWidth($0.label + "    " + $0.shortcut) }.max() ?? 80) + 40
        let box = Rect(x: menuRects[menu].x, y: menuH, width: width, height: items.count * menuRowH + 4)
        parts.append(PadPart(box, .menuBox))
        itemRects = []
        for (index, item) in items.enumerated() {
            let frame = Rect(x: box.x + 2, y: box.y + 2 + index * menuRowH, width: box.width - 4, height: menuRowH)
            let isEnabled = isEnabled(item.id)
            // `hoverItem` counts the enabled items, like `itemRects`.
            parts.append(PadPart(frame, .menuItem(ItemLook(
                label: item.label, shortcut: item.shortcut, hasSeparator: item.separator && index > 0, isEnabled: isEnabled,
                isHovered: isEnabled && hoverItem == itemRects.count, isChecked: isChecked(item.id)))))
            if isEnabled { itemRects.append((frame, item)) }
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

    private func isChecked(_ id: String) -> Bool {
        switch id {
        case "wrap": return session.options.wrapToFit
        case "overstrike": return doc.overstrike
        case "statusline": return session.options.statusLine
        default: return false
        }
    }
}
