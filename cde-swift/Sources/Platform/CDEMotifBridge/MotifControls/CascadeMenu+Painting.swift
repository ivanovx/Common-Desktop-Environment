import CCairo
import CDEGeometry
import CX11
import MotifGraphics
import MotifTheme
import MotifX11

extension CascadeMenuEntry {
    var isSeparatorRow: Bool {
        if case .separator = kind { return true }
        return false
    }
}

extension CascadeMenu {
    // MARK: Painting

    func paint(_ level: Level, banner: CascadeMenuBanner?, context: OpaquePointer) {
        let width = Double(level.width)
        let height = Double(level.height)
        CairoDrawing.fill(context, PixelRect(x: 0, y: 0, width: level.width, height: level.height),
                          style.background)
        if let banner {
            paintBanner(banner, width: level.banner, height: level.height, context: context)
        }
        // 1px frame with a light inner edge: the raised GTK2 menu look.
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.border)
        cairo_rectangle(context, 0.5, 0.5, width - 1, height - 1)
        cairo_stroke(context)
        CairoDrawing.setSource(context, style.light)
        cairo_move_to(context, Double(level.banner) + 1.5, height - 2)
        cairo_line_to(context, Double(level.banner) + 1.5, 1.5)
        cairo_line_to(context, width - 2, 1.5)
        cairo_stroke(context)
        for index in level.entries.indices {
            paintRow(level, index: index, context: context)
        }
    }

    private func paintBanner(_ banner: CascadeMenuBanner, width: Int, height: Int, context: OpaquePointer) {
        if let gradient = ThemeCache.shared.linearGradient(
            x0: 0, y0: 0, x1: Double(width), y1: 0,
            stops: [GradientStop(0, style.bannerLeft), GradientStop(1, style.bannerRight)]) {
            cairo_rectangle(context, 0, 0, Double(width), Double(height))
            cairo_set_source(context, gradient)
            cairo_fill(context)
        }
        // Reads bottom to top, anchored at the bottom like the JDS banner.
        if let logo = banner.logo {
            let across = min(Double(width) - 2 * style.logoMargin,
                             (Double(height) - 2 * style.logoMargin) / logo.aspectRatio)
            cairo_save(context)
            cairo_translate(context, (Double(width) - across) / 2, Double(height) - style.logoMargin)
            cairo_rotate(context, -Double.pi / 2)
            logo.draw(context, x: 0, y: 0, height: across, color: style.bannerText)
            cairo_restore(context)
            return
        }
        CairoDrawing.font(context, style.fontFamily, size: style.bannerFontSize, bold: true)
        cairo_save(context)
        cairo_translate(context, Double(width) / 2 + style.bannerFontSize * 0.36, Double(height) - 10)
        cairo_rotate(context, -Double.pi / 2)
        CairoDrawing.setSource(context, RGBColor(hex: 0x0F1089))
        CairoDrawing.showText(context, banner.text, x: 1, y: 1)
        CairoDrawing.setSource(context, style.bannerText)
        CairoDrawing.showText(context, banner.text, x: 0, y: 0)
        cairo_restore(context)
    }

    private func paintRow(_ level: Level, index: Int, context: OpaquePointer) {
        let entry = level.entries[index]
        let rect = level.rowRect(index, style: style)
        CairoDrawing.fill(context, rect, style.background)
        let x = Double(rect.x)
        let y = Double(rect.y)
        let width = Double(rect.width)
        let height = Double(rect.height)
        if case .separator = entry.kind {
            cairo_set_line_width(context, 1)
            CairoDrawing.setSource(context, style.separatorDark)
            cairo_move_to(context, x + 4, (y + height / 2).rounded(.down) + 0.5)
            cairo_line_to(context, x + width - 4, (y + height / 2).rounded(.down) + 0.5)
            cairo_stroke(context)
            CairoDrawing.setSource(context, style.light)
            cairo_move_to(context, x + 4, (y + height / 2).rounded(.down) + 1.5)
            cairo_line_to(context, x + width - 4, (y + height / 2).rounded(.down) + 1.5)
            cairo_stroke(context)
            return
        }
        let highlighted = level.selected == index && entry.isSelectable
        if highlighted {
            CairoDrawing.roundedRectangle(context, x: x + 0.5, y: y + 0.5, width: width - 1, height: height - 1,
                                          radius: 2)
            CairoDrawing.verticalGradient(context, top: y, bottom: y + height,
                                          from: style.selectionTop, to: style.selectionBottom, preserve: true)
            cairo_set_line_width(context, 1)
            CairoDrawing.setSource(context, style.selectionBorder)
            cairo_stroke(context)
        }
        let iconX = x + 5
        if entry.isChecked {
            let left = iconX + Double(level.iconSize) / 2 - 5
            let middle = y + height / 2
            CairoDrawing.setSource(context, highlighted ? style.selectedText : style.text)
            cairo_set_line_width(context, 2)
            cairo_move_to(context, left, middle)
            cairo_line_to(context, left + 4, middle + 4)
            cairo_line_to(context, left + 11, middle - 5)
            cairo_stroke(context)
        } else if let key = entry.iconKey, let icon = iconProvider(key, level.iconSize) {
            let iconY = y + (height - Double(level.iconSize)) / 2
            let (iconWidth, iconHeight) = CairoDrawing.imageSize(icon)
            cairo_save(context)
            cairo_translate(context, iconX, iconY)
            if iconWidth != Double(level.iconSize) || iconHeight != Double(level.iconSize) {
                cairo_scale(context, Double(level.iconSize) / iconWidth, Double(level.iconSize) / iconHeight)
            }
            cairo_set_source_surface(context, icon, 0, 0)
            cairo_pattern_set_filter(cairo_get_source(context), CAIRO_FILTER_GOOD)
            cairo_paint_with_alpha(context, entry.isSelectable ? 1 : 0.45)
            cairo_restore(context)
        }
        CairoDrawing.font(context, style.fontFamily, size: style.fontSize)
        var color = highlighted ? style.selectedText : style.text
        if !entry.isSelectable { color = RGBColor(hex: 0x8A8C8F) }
        CairoDrawing.setSource(context, color)
        CairoDrawing.showText(context, entry.label, x: iconX + Double(level.iconSize) + 8,
                              y: (y + height / 2 + style.fontSize * 0.36).rounded())
        if let shortcut = entry.shortcut {
            if !highlighted { CairoDrawing.setSource(context, RGBColor(hex: 0x8A8C8F)) }
            let advance = CairoDrawing.extents(context, shortcut).x_advance
            CairoDrawing.showText(context, shortcut, x: (x + width - 12 - advance).rounded(),
                                  y: (y + height / 2 + style.fontSize * 0.36).rounded())
            CairoDrawing.setSource(context, color)
        }
        if entry.children != nil {
            let arrowX = x + width - 12
            let middle = y + height / 2
            cairo_move_to(context, arrowX, middle - 4)
            cairo_line_to(context, arrowX + 4, middle)
            cairo_line_to(context, arrowX, middle + 4)
            cairo_close_path(context)
            cairo_fill(context)
        }
    }
}
