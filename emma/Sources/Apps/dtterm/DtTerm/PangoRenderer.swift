import DtTermCore
import DtTermPango
import DtTermSystem
import MotifTheme
import MotifX11

final class PangoRenderer {
    let display: OpaquePointer
    let window: Window
    let visual: UnsafeMutablePointer<Visual>
    let colormap: Colormap
    let menuHeight: Int
    let scrollbarWidth = 18
    private(set) var cellWidth: Int
    private(set) var cellHeight: Int

    private let surface: OpaquePointer
    private let context: OpaquePointer
    private let layout: OpaquePointer
    private var fontDescription: OpaquePointer
    /// The style that the layout has now; nil after a change of the font.
    private var layoutAttributes: TerminalCell.Attributes?
    private let map: UnsafeMutablePointer<PangoFontMap>

    init(display: OpaquePointer, window: Window, visual: UnsafeMutablePointer<Visual>,
         colormap: Colormap, fontName: String, width: Int, height: Int,
         menuBarVisible: Bool = true) throws {
        self.display = display; self.window = window; self.visual = visual; self.colormap = colormap
        menuHeight = menuBarVisible ? MotifTheme.menuBarHeight : 0
        guard let surface = cairo_xlib_surface_create(display, window, visual, Int32(DisplayScale.physical(width)),
                                                      Int32(DisplayScale.physical(height))) else {
            throw RendererError.initializationFailed
        }
        // Everything here is in logical pixels.
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        guard let context = cairo_create(surface),
              let map = pango_cairo_font_map_get_default(),
              let pangoContext = pango_font_map_create_context(map),
              let layout = pango_layout_new(pangoContext),
              let description = fontName.withCString({ pango_font_description_from_string($0) }) else {
            throw RendererError.initializationFailed
        }
        self.surface = surface; self.context = context; self.map = map
        self.layout = layout; fontDescription = description
        pango_layout_set_font_description(layout, description)
        "M".withCString { pango_layout_set_text(layout, $0, 1) }
        var glyphWidth: Int32 = 0, glyphHeight: Int32 = 0
        pango_layout_get_pixel_size(layout, &glyphWidth, &glyphHeight)
        cellWidth = max(1, Int(glyphWidth)); cellHeight = max(1, Int(glyphHeight))
    }

    enum RendererError: Error { case initializationFailed }

    /// What a row of the screen shows. A row is painted when this changes.
    private struct RowContent: Equatable {
        var cells: [TerminalCell]
        var selection: Range<Int>?
        /// The column of the cursor, when it is visible in this row.
        var cursor: Int?
        /// Whether the keys come here; else the cursor is only a frame.
        var hasFocus = false
    }

    /// The rows on the screen; empty when all has to be painted.
    private var painted: [RowContent] = []
    private var paintedScrollbar: [Int] = []

    /// Forgets what is on the screen: the next draw() paints everything.
    func invalidate() { painted.removeAll(keepingCapacity: true) }

    func resize(width: Int, height: Int) {
        invalidate()
        cairo_xlib_surface_set_size(surface, Int32(DisplayScale.physical(width)), Int32(DisplayScale.physical(height)))
    }

    func setFont(_ fontName: String) {
        invalidate()
        guard let next = fontName.withCString({ pango_font_description_from_string($0) }) else { return }
        pango_font_description_free(fontDescription); fontDescription = next
        layoutAttributes = nil
        glyphTables.removeAll()
        pango_layout_set_font_description(layout, fontDescription)
        "M".withCString { pango_layout_set_text(layout, $0, 1) }
        var glyphWidth: Int32 = 0, glyphHeight: Int32 = 0
        pango_layout_get_pixel_size(layout, &glyphWidth, &glyphHeight)
        cellWidth = max(1, Int(glyphWidth)); cellHeight = max(1, Int(glyphHeight))
    }

    /// Paints the rows that changed since the last call, or everything after
    /// invalidate(). An overlay lies over the rows, so with one all is painted.
    func draw(_ terminal: TerminalBuffer, width: Int, height: Int, scrollbackOffset: Int,
              selectedRange: ((column: Int, row: Int), (column: Int, row: Int))?,
              hasFocus: Bool, cursorVisible: Bool, scrollbarDragging: Bool = false,
              showScrollbar: Bool = true, overlay: TerminalOverlay? = nil) {
        cairo_save(context)
        let visibleRows = min(terminal.rows, max(1, height - menuHeight) / cellHeight)
        if overlay != nil || painted.count != visibleRows { invalidate() }
        let paintsAll = painted.isEmpty
        if paintsAll {
            drawBackground(terminal, width: width, height: height, showScrollbar: showScrollbar)
            paintedScrollbar = []
        }
        let offset = min(terminal.historyRows, scrollbackOffset)
        let hasCursor = cursorVisible && terminal.cursorVisible && scrollbackOffset == 0
        for screenRow in 0..<visibleRows {
            let cells = terminal.visibleLine(screenRow, scrollbackOffset: scrollbackOffset)
            let cursor = hasCursor && screenRow == terminal.cursorRow ? terminal.cursorColumn : nil
            let content = RowContent(
                cells: cells,
                selection: selectedColumns(terminal.historyRows - offset + screenRow, count: cells.count, selectedRange),
                cursor: cursor, hasFocus: cursor != nil && hasFocus
            )
            if !paintsAll, painted[screenRow] == content { continue }
            drawRow(content, y: menuHeight + screenRow * cellHeight, terminal: terminal)
            if paintsAll { painted.append(content) } else { painted[screenRow] = content }
        }
        if showScrollbar {
            let state = [width, height, scrollbackOffset, terminal.maximumScrollbackOffset, terminal.rows, scrollbarDragging ? 1 : 0]
            if state != paintedScrollbar {
                drawScrollbar(terminal, width: width, height: height, offset: scrollbackOffset, dragging: scrollbarDragging)
                paintedScrollbar = state
            }
        }
        if let overlay {
            drawOverlay(overlay, width: width, height: height)
            invalidate()
        }
        cairo_restore(context)
        cairo_surface_flush(surface)
        XFlush(display)
    }

    private func drawBackground(_ terminal: TerminalBuffer, width: Int, height: Int, showScrollbar: Bool) {
        setRGB(0xc0c0c0)
        cairo_paint(context)
        if menuHeight > 0 { drawMenuBar(width: width) }
        let paper = rgb(Int(terminal.defaultBackground), faint: false)
        cairo_set_source_rgb(context, paper.0, paper.1, paper.2)
        cairo_rectangle(context, 0, Double(menuHeight), Double(max(1, width - (showScrollbar ? scrollbarWidth : 0))),
                        Double(max(1, height - menuHeight)))
        cairo_fill(context)
    }

    /// The text of the run being painted, as UTF-8; kept for its memory.
    private var runText: [UInt8] = []
    /// Its glyphs, when all of them are in the table of its style.
    private var runGlyphs: [cairo_glyph_t] = []
    /// By weight and slant; nil when that style has to be laid out.
    private var glyphTables: [UInt8: GlyphTable?] = [:]

    /// Gives the layout the weight and slant of `attributes`.
    private func selectFont(_ attributes: TerminalCell.Attributes) {
        guard layoutAttributes != attributes else { return }
        layoutAttributes = attributes
        pango_font_description_set_weight(fontDescription, attributes.contains(.bold) ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_NORMAL)
        pango_font_description_set_style(fontDescription, attributes.contains(.italic) ? PANGO_STYLE_ITALIC : PANGO_STYLE_NORMAL)
        pango_layout_set_font_description(layout, fontDescription)
        pango_cairo_update_layout(context, layout)
    }

    private func glyphTable(_ attributes: TerminalCell.Attributes) -> GlyphTable? {
        if let table = glyphTables[attributes.rawValue] { return table }
        selectFont(attributes)
        let table = GlyphTable(layout: layout, cellWidth: cellWidth)
        glyphTables[attributes.rawValue] = .some(table)
        return table
    }

    /// Paints the cells `columns` of `row`, which look alike.
    private func drawText(_ row: [TerminalCell], _ columns: Range<Int>, y: Double,
                          attributes: TerminalCell.Attributes, terminal: TerminalBuffer) {
        let font = attributes.intersection([.bold, .italic])
        let table = glyphTable(font)
        // An unknown character is looked up with the layout.
        selectFont(font)
        // Where the text stands; a character of another font is laid out alone
        // and put on the same line.
        let baseline = table?.baseline ?? Double(cellHeight) * 0.8
        runGlyphs.removeAll(keepingCapacity: true)
        for column in columns where row[column].glyph != 0x20 {
            guard row[column].width != 0 else { continue }
            let x = Double(column * cellWidth)
            if let glyph = table?.glyph(for: row[column]) {
                runGlyphs.append(cairo_glyph_t(index: glyph, x: x, y: y + baseline))
            } else {
                drawAlone(row[column], x: x, y: y, baseline: table == nil ? nil : baseline, terminal: terminal)
            }
        }
        if let table, !runGlyphs.isEmpty {
            cairo_set_scaled_font(context, table.font)
            cairo_show_glyphs(context, runGlyphs, Int32(runGlyphs.count))
        }
    }

    /// One character through Pango, at its own cell: a row in one piece would
    /// drift away from the cells when a character is wider or narrower.
    private func drawAlone(_ cell: TerminalCell, x: Double, y: Double, baseline: Double?, terminal: TerminalBuffer) {
        runText.removeAll(keepingCapacity: true)
        terminal.appendText(of: cell, to: &runText)
        runText.withUnsafeBytes {
            pango_layout_set_text(layout, $0.bindMemory(to: CChar.self).baseAddress, Int32($0.count))
        }
        pango_cairo_update_layout(context, layout)
        let shift = baseline.map { $0 - Double(pango_layout_get_baseline(layout)) / Double(PANGO_SCALE) } ?? 0
        cairo_move_to(context, x, y + shift)
        pango_cairo_show_layout(context, layout)
    }

    private func drawRow(_ content: RowContent, y rowTop: Int, terminal: TerminalBuffer) {
        let row = content.cells
        guard !row.isEmpty else { return }
        let y = Double(rowTop)
        cairo_save(context)
        defer { cairo_restore(context) }
        // Nothing of a row may stay in its neighbours: they are not painted with it.
        cairo_rectangle(context, 0, y, Double(row.count * cellWidth), Double(cellHeight))
        cairo_clip(context)
        var column = 0
        while column < row.count {
            let cell = row[column]
            if cell.width == 0 { column += 1; continue }
            let style = RunStyle(cell, isSelected: content.selection?.contains(column) == true)
            let runStart = column
            var isBlank = true
            while column < row.count {
                let next = row[column]
                if next.width != 0 {
                    guard RunStyle(next, isSelected: content.selection?.contains(column) == true) == style else { break }
                    if next.glyph != 0x20 { isBlank = false }
                }
                column += max(1, Int(next.width))
            }
            let x = Double(runStart * cellWidth), width = Double((column - runStart) * cellWidth)
            let bg = rgb(Int(style.background), faint: false)
            cairo_set_source_rgb(context, bg.0, bg.1, bg.2)
            cairo_rectangle(context, x, y, width, Double(cellHeight))
            cairo_fill(context)
            let fg = rgb(Int(style.foreground), faint: style.attributes.contains(.faint))
            cairo_set_source_rgb(context, fg.0, fg.1, fg.2)
            if !isBlank {
                drawText(row, runStart..<min(column, row.count), y: y, attributes: style.attributes, terminal: terminal)
            }
            if style.underline > 0 {
                cairo_set_line_width(context, style.underline > 1 ? 2 : 1)
                cairo_move_to(context, x, y + Double(cellHeight - 1))
                cairo_line_to(context, x + width, y + Double(cellHeight - 1))
                cairo_stroke(context)
            }
            if style.attributes.contains(.strike) {
                cairo_set_line_width(context, 1)
                cairo_move_to(context, x, y + Double(cellHeight / 2))
                cairo_line_to(context, x + width, y + Double(cellHeight / 2))
                cairo_stroke(context)
            }
        }
        if let cursor = content.cursor, row.indices.contains(cursor) {
            drawCursor(row, cursor, y: y, isFilled: content.hasFocus, terminal: terminal)
        }
    }

    /// A block in the colour of the text, with the character in the colour of
    /// its background; only a frame in a window without the focus.
    private func drawCursor(_ row: [TerminalCell], _ column: Int, y: Double, isFilled: Bool, terminal: TerminalBuffer) {
        let cell = row[column], style = RunStyle(cell, isSelected: false)
        let x = Double(column * cellWidth), width = Double(cellWidth * max(1, Int(cell.width)))
        let ink = rgb(Int(style.foreground), faint: false), paper = rgb(Int(style.background), faint: false)
        cairo_set_source_rgb(context, ink.0, ink.1, ink.2)
        guard isFilled else {
            cairo_set_line_width(context, 1)
            cairo_rectangle(context, x + 0.5, y + 0.5, width - 1, Double(cellHeight - 1))
            return cairo_stroke(context)
        }
        cairo_rectangle(context, x, y, width, Double(cellHeight))
        cairo_fill(context)
        guard cell.glyph != 0x20 else { return }
        cairo_set_source_rgb(context, paper.0, paper.1, paper.2)
        drawText(row, column..<(column + 1), y: y, attributes: style.attributes, terminal: terminal)
    }

    /// Cells that look alike are painted as one run of text.
    private struct RunStyle: Equatable {
        var foreground: UInt32
        var background: UInt32
        var attributes: TerminalCell.Attributes
        var underline: UInt8

        init(_ cell: TerminalCell, isSelected: Bool) {
            foreground = cell.foreground; background = cell.background
            if cell.attributes.contains(.inverse) { swap(&foreground, &background) }
            if isSelected { foreground = 15; background = 40 }
            attributes = cell.attributes.subtracting(.inverse)
            underline = cell.underline
        }
    }

    /// The selected columns of a row with `count` cells.
    private func selectedColumns(_ row: Int, count: Int,
                                 _ selection: ((column: Int, row: Int), (column: Int, row: Int))?) -> Range<Int>? {
        guard let (a, b) = selection else { return nil }
        let forward = a.row < b.row || (a.row == b.row && a.column <= b.column)
        let low = forward ? a : b, high = forward ? b : a
        guard row >= low.row, row <= high.row else { return nil }
        let first = row == low.row ? max(0, low.column) : 0
        let end = row == high.row ? min(count, high.column + 1) : count
        return first < end ? first..<end : nil
    }

    private func drawMenuBar(width: Int) {
        let gradient = cairo_pattern_create_linear(0, 0, 0, Double(menuHeight))
        cairo_pattern_add_color_stop_rgb(gradient, 0,
            Double((MotifTheme.controlTop >> 16) & 255) / 255,
            Double((MotifTheme.controlTop >> 8) & 255) / 255,
            Double(MotifTheme.controlTop & 255) / 255)
        cairo_pattern_add_color_stop_rgb(gradient, 1,
            Double((MotifTheme.controlBottom >> 16) & 255) / 255,
            Double((MotifTheme.controlBottom >> 8) & 255) / 255,
            Double(MotifTheme.controlBottom & 255) / 255)
        cairo_rectangle(context, 0, 0, Double(width), Double(menuHeight))
        cairo_set_source(context, gradient)
        cairo_fill(context)
        cairo_pattern_destroy(gradient)
        setRGB(Int(MotifTheme.controlHighlight))
        cairo_move_to(context, 0, 0.5); cairo_line_to(context, Double(width), 0.5); cairo_stroke(context)
        setRGB(Int(MotifTheme.text))
        for menu in TerminalMenu.allCases {
            menu.title.withCString { pango_layout_set_text(layout, $0, -1) }
            selectFont([])
            pango_cairo_update_layout(context, layout)
            cairo_move_to(context, Double(menu.titleRange.lowerBound + 9), 5)
            pango_cairo_show_layout(context, layout)
        }
        setRGB(Int(MotifTheme.controlShadow))
        cairo_move_to(context, 0, Double(menuHeight) - 0.5)
        cairo_line_to(context, Double(width), Double(menuHeight) - 0.5)
        cairo_stroke(context)
    }

    private func drawScrollbar(_ terminal: TerminalBuffer, width: Int, height: Int, offset: Int, dragging: Bool) {
        let x = Double(width - scrollbarWidth), y = Double(menuHeight)
        let h = Double(max(1, height - menuHeight))
        setRGB(0xaaaaaa); cairo_rectangle(context, x, y, Double(scrollbarWidth), h); cairo_fill(context)
        setRGB(0x707070)
        cairo_set_line_width(context, 1)
        cairo_move_to(context, x + 0.5, y); cairo_line_to(context, x + 0.5, y + h); cairo_stroke(context)
        let total = max(1, terminal.maximumScrollbackOffset + terminal.rows)
        let thumbHeight = max(18.0, h * Double(terminal.rows) / Double(total))
        let maxOffset = max(1, terminal.maximumScrollbackOffset)
        let top = y + max(0, h - thumbHeight) * Double(maxOffset - min(maxOffset, max(0, offset))) / Double(maxOffset)
        let thumbY = dragging ? y + max(0, h - thumbHeight) * Double(maxOffset - min(maxOffset, max(0, offset))) / Double(maxOffset) : top
        setRGB(dragging ? 0x707e8c : 0x888888)
        cairo_rectangle(context, x + 3, thumbY + 2, Double(scrollbarWidth - 6), min(thumbHeight - 4, h - 4))
        cairo_fill(context)
    }

    private func drawOverlay(_ overlay: TerminalOverlay, width: Int, height: Int) {
        switch overlay {
        case .menu(let menu):
            selectFont([])
            cairo_set_line_width(context, 1)
            let x = Double(menu.x), y = Double(menu.y), w = Double(menu.width), h = Double(menu.height)
            setRGB(Int(MotifTheme.controlBorder)); cairo_rectangle(context, x + 2, y + 2, w, h); cairo_fill(context)
            setRGB(Int(MotifTheme.controlTop)); cairo_rectangle(context, x, y, w, h); cairo_fill(context)
            setRGB(Int(MotifTheme.controlHighlight))
            cairo_move_to(context, x + 0.5, y + h); cairo_line_to(context, x + 0.5, y + 0.5); cairo_line_to(context, x + w, y + 0.5); cairo_stroke(context)
            setRGB(Int(MotifTheme.controlShadow))
            cairo_move_to(context, x + w - 0.5, y); cairo_line_to(context, x + w - 0.5, y + h - 0.5); cairo_line_to(context, x, y + h - 0.5); cairo_stroke(context)
            for (index, command) in menu.commands.enumerated() {
                let itemY = y + Double(index * menu.itemHeight), itemHeight = Double(menu.itemHeight)
                guard let command else {
                    setRGB(Int(MotifTheme.controlShadow))
                    cairo_move_to(context, x + 8, itemY + itemHeight / 2); cairo_line_to(context, x + w - 8, itemY + itemHeight / 2)
                    cairo_stroke(context)
                    continue
                }
                if index == menu.highlighted {
                    setRGB(Int(MotifTheme.controlHighlight))
                    cairo_rectangle(context, x + 2, itemY + 2, w - 4, itemHeight - 4); cairo_fill(context)
                }
                setRGB(Int(menu.disabled.contains(command) ? MotifTheme.controlShadow : MotifTheme.text))
                command.label.withCString { pango_layout_set_text(layout, $0, -1) }
                pango_cairo_update_layout(context, layout)
                cairo_move_to(context, x + 12, itemY + 4)
                pango_cairo_show_layout(context, layout)
            }
        case .dialog(let title, let lines):
            selectFont([])
            let boxWidth = min(480, max(310, width - 48)), lineHeight = max(24, cellHeight + 8)
            let boxHeight = min(height - 48, 62 + lines.count * lineHeight)
            let x = (width - boxWidth) / 2, y = (height - boxHeight) / 2
            setRGB(Int(MotifTheme.controlBorder)); cairo_rectangle(context, Double(x + 4), Double(y + 4), Double(boxWidth), Double(boxHeight)); cairo_fill(context)
            setRGB(Int(MotifTheme.controlTop)); cairo_rectangle(context, Double(x), Double(y), Double(boxWidth), Double(boxHeight)); cairo_fill(context)
            setRGB(Int(MotifTheme.controlShadow)); cairo_rectangle(context, Double(x), Double(y), Double(boxWidth), Double(boxHeight)); cairo_stroke(context)
            setRGB(Int(MotifTheme.text)); title.withCString { pango_layout_set_text(layout, $0, -1) }; pango_cairo_update_layout(context, layout)
            cairo_move_to(context, Double(x + 14), Double(y + 10)); pango_cairo_show_layout(context, layout)
            for (index, line) in lines.enumerated() {
                line.withCString { pango_layout_set_text(layout, $0, -1) }; pango_cairo_update_layout(context, layout)
                cairo_move_to(context, Double(x + 18), Double(y + 48 + index * lineHeight)); pango_cairo_show_layout(context, layout)
            }
        }
    }

    private func setRGB(_ rgb: Int) {
        cairo_set_source_rgb(context, Double((rgb >> 16) & 255) / 255,
            Double((rgb >> 8) & 255) / 255, Double(rgb & 255) / 255)
    }

    private static let ansiColors = [
        0x000000, 0xcc0000, 0x00aa00, 0xaa8800, 0x3366cc, 0xaa44aa, 0x00aaaa, 0xcccccc,
        0x666666, 0xff5555, 0x55dd55, 0xffff55, 0x6699ff, 0xff66ff, 0x55ffff, 0xffffff,
    ]
    /// The steps of red, green and blue in the 6×6×6 cube of colours.
    private static let cubeLevels = [0, 95, 135, 175, 215, 255]

    private func rgb(_ index: Int, faint: Bool) -> (Double, Double, Double) {
        let value: Int
        if index >= 0x1000000 { value = index & 0xFFFFFF }
        else {
            let n = max(0, index)
            // 16...271 are the 256 colours, the first 16 of them again the ANSI ones.
            let color = n - 16 - 16
            if n < 16 { value = Self.ansiColors[n] }
            else if n < 32 { value = Self.ansiColors[n - 16] }
            else if n < 248 {
                let levels = Self.cubeLevels
                value = (levels[color / 36] << 16) | (levels[(color / 6) % 6] << 8) | levels[color % 6]
            } else {
                let gray = 8 + min(23, n - 248) * 10; value = (gray << 16) | (gray << 8) | gray
            }
        }
        let factor = faint ? 0.62 : 1.0
        return (Double((value >> 16) & 255) / 255 * factor,
                Double((value >> 8) & 255) / 255 * factor,
                Double(value & 255) / 255 * factor)
    }
}
