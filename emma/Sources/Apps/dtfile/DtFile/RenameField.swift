import EDSGeometry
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

/// The box in which a file name is edited, on the desktop and in views.
enum RenameField {
    static func paint(_ cairo: OpaquePointer, _ editor: TextEditor, in rect: PixelRect) {
        CairoDrawing.fill(cairo, rect, RGBColor(hex: 0xFFFFFF))
        CairoDrawing.setSource(cairo, RGBColor(hex: 0x0A246A))
        cairo_set_line_width(cairo, 1)
        cairo_rectangle(cairo, Double(rect.x) + 0.5, Double(rect.y) + 0.5, Double(rect.width - 1),
                        Double(rect.height - 1))
        cairo_stroke(cairo)
        cairo_save(cairo)
        cairo_rectangle(cairo, Double(rect.x + 3), Double(rect.y + 1), Double(rect.width - 6), Double(rect.height - 2))
        cairo_clip(cairo)
        func advance(_ count: Int) -> Double { TextLayout.width(String(editor.characters[..<count]), size: 11) }
        let room = Double(rect.width - 12)
        let caret = advance(editor.caret)
        // Long names scroll so that the caret stays visible.
        let left = Double(rect.x + 5) - max(0, caret - room)
        let baseline = Double(rect.y + rect.height / 2 + 4)
        CairoDrawing.font(cairo, size: 11)
        CairoDrawing.setSource(cairo, RGBColor(hex: 0x000000))
        CairoDrawing.showText(cairo, editor.text, x: left, y: baseline)
        if editor.selection.isEmpty {
            cairo_rectangle(cairo, (left + caret).rounded(), Double(rect.y + 3), 1, Double(rect.height - 6))
            cairo_fill(cairo)
        } else {
            let start = left + advance(editor.selection.lowerBound), end = left + advance(editor.selection.upperBound)
            cairo_rectangle(cairo, start, Double(rect.y + 3), end - start, Double(rect.height - 6))
            CairoDrawing.setSource(cairo, RGBColor(hex: 0x316AC5))
            cairo_fill_preserve(cairo)
            cairo_clip(cairo)
            CairoDrawing.setSource(cairo, RGBColor(hex: 0xFFFFFF))
            CairoDrawing.showText(cairo, editor.text, x: left, y: baseline)
        }
        cairo_restore(cairo)
    }
}
