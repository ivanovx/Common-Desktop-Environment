import CDEGeometry
import DesktopModel
import CCairo
import CX11
import DtFileCore
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

extension DesktopView {
    // MARK: Painting

    func paint(_ cairo: OpaquePointer) {
        var left = 0.0, top = 0.0, right = 0.0, bottom = 0.0
        cairo_clip_extents(cairo, &left, &top, &right, &bottom)
        let clip = PixelRect(x: Int(left), y: Int(top), width: Int(right - left), height: Int(bottom - top))
        hasPainted = true
        if let background {
            cairo_set_source_surface(cairo, background, 0, 0)
            cairo_paint(cairo)
        } else {
            CairoDrawing.fill(cairo, clip, RGBColor(hex: settings.color))
        }
        var offset: (x: Int, y: Int)?
        if case .arrange(let x, let y) = press { offset = (pointer.x - x, pointer.y - y) }
        for item in items {
            let cell = rect(item.id)
            if !cell.intersection(clip).isEmpty { paint(item, in: cell, cairo, opacity: 1) }
            if let offset, selected.contains(item.id) {
                paint(item, in: PixelRect(x: cell.x + offset.x, y: cell.y + offset.y, width: cell.width,
                                          height: cell.height), cairo, opacity: 0.6)
            }
        }
        if case .band(let x, let y, _) = press {
            let band = bandRect(x, y)
            cairo_rectangle(cairo, Double(band.x) + 0.5, Double(band.y) + 0.5, Double(band.width - 1),
                            Double(band.height - 1))
            cairo_set_source_rgba(cairo, 0.19, 0.42, 0.77, 0.35)
            cairo_fill_preserve(cairo)
            cairo_set_source_rgb(cairo, 0.19, 0.42, 0.77)
            cairo_set_line_width(cairo, 1)
            cairo_stroke(cairo)
        }
        if let rename, !rect(rename.id).isEmpty {
            RenameField.paint(cairo, rename.editor, in: renameRect(rename.id, rename.editor))
        }
    }

    func paint(_ item: Item, in cell: PixelRect, _ cairo: OpaquePointer, opacity: Double) {
        let isSelected = selected.contains(item.id) || dropHighlight == item.id
        let isCut = item.entry.map { context.clipboard.isCut($0.path) } ?? false
        let alpha = isCut ? opacity * 0.5 : opacity
        let icon = iconRect(cell)
        if let image = context.icon(item.icon, size: Self.iconSize) {
            cairo_set_source_surface(cairo, image, Double(icon.x), Double(icon.y))
            cairo_paint_with_alpha(cairo, alpha)
            if isSelected {
                cairo_set_source_rgba(cairo, 0.19, 0.42, 0.77, 0.45 * alpha)
                cairo_mask_surface(cairo, image, Double(icon.x), Double(icon.y))
            }
        }
        if item.entry?.isSymlink == true {
            // The shortcut arrow.
            let x = Double(icon.x), y = Double(icon.maxY - 14)
            cairo_rectangle(cairo, x + 0.5, y + 0.5, 13, 13)
            cairo_set_source_rgba(cairo, 1, 1, 1, alpha)
            cairo_fill_preserve(cairo)
            cairo_set_source_rgba(cairo, 0.2, 0.2, 0.2, alpha)
            cairo_set_line_width(cairo, 1)
            cairo_stroke(cairo)
            cairo_move_to(cairo, x + 4, y + 10)
            cairo_line_to(cairo, x + 9.5, y + 4.5)
            cairo_move_to(cairo, x + 5.5, y + 4.5)
            cairo_line_to(cairo, x + 9.5, y + 4.5)
            cairo_line_to(cairo, x + 9.5, y + 8.5)
            cairo_set_line_width(cairo, 1.5)
            cairo_stroke(cairo)
        }
        if rename?.id == item.id { return }
        let lines = labelLines(item.title)
        let label = labelRect(cell, lines)
        if isSelected {
            CairoDrawing.roundedRectangle(cairo, x: Double(label.x), y: Double(label.y), width: Double(label.width),
                                          height: Double(label.height), radius: 3)
            cairo_set_source_rgba(cairo, 0.19, 0.42, 0.77, alpha)
            cairo_fill(cairo)
        }
        CairoDrawing.font(cairo, size: 11)
        for (index, line) in lines.enumerated() {
            let x = (Double(cell.x) + (Double(cell.width) - TextLayout.width(line, size: 11)) / 2).rounded()
            let y = Double(label.y + 12 + index * 15)
            if !isSelected {
                // Readable on light and dark pictures alike.
                cairo_set_source_rgba(cairo, 0, 0, 0, 0.45 * alpha)
                for (dx, dy) in [(-1.0, 0.0), (1, 0), (0, -1), (0, 1), (1, 1)] {
                    CairoDrawing.showText(cairo, line, x: x + dx, y: y + dy)
                }
            }
            cairo_set_source_rgba(cairo, 1, 1, 1, alpha)
            CairoDrawing.showText(cairo, line, x: x, y: y)
        }
        if focused == item.id, hasFocus, !isSelected {
            cairo_rectangle(cairo, Double(label.x) + 0.5, Double(label.y) + 0.5, Double(label.width - 1),
                            Double(label.height - 1))
            cairo_set_source_rgba(cairo, 1, 1, 1, 0.8)
            cairo_set_line_width(cairo, 1)
            cairo_stroke(cairo)
        }
    }

    func renameRect(_ id: String, _ editor: TextEditor) -> PixelRect {
        let cell = rect(id)
        let width = min(260, max(Self.cellWidth - 4, Int(TextLayout.width(editor.text, size: 11)) + 18))
        let x = max(2, min(surface.width - width - 2, cell.x + (cell.width - width) / 2))
        return PixelRect(x: x, y: cell.y + 55, width: width, height: 21)
    }

    func bandRect(_ x: Int, _ y: Int) -> PixelRect {
        PixelRect(x: min(x, pointer.x), y: min(y, pointer.y), width: abs(x - pointer.x) + 1,
                  height: abs(y - pointer.y) + 1)
    }
}
