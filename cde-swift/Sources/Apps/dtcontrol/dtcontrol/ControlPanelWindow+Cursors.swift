import CCairo
import CDEGeometry
import CDEImages
import DtControlCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

extension ControlPanelWindow {
    /// 0: the size that libXcursor finds for the screen.
    private static let cursorSizes = [0, 24, 32, 48, 64, 96]
    /// The cursors of the preview: names in newer and older themes.
    private static let previewCursors = [
        ["default", "left_ptr"], ["pointer", "hand2", "hand1"], ["text", "xterm"], ["wait", "watch"], ["progress", "left_ptr_watch"],
        ["move", "fleur"], ["ew-resize", "sb_h_double_arrow"], ["nwse-resize", "bottom_right_corner"], ["not-allowed", "crossed_circle"],
    ]

    func buildCursors() {
        let themes = CursorTheme.installed(in: CursorTheme.searchPath()), preferences = app.preferences
        guard !themes.isEmpty else {
            paragraph("No cursor themes are installed.")
            mouseButton()
            return
        }
        let id = preferences.value(["dtcontrol", "Xcursor", "theme"], ["Dtcontrol", "Xcursor", "Theme"])
            ?? preferences.value(["Xcursor", "theme"], ["Xcursor", "Theme"])
        let sizeText = preferences.value(["Xcursor", "size"], ["Xcursor", "Size"])
        var theme = themes.firstIndex { $0.id == id } ?? themes.firstIndex { $0.id == "elementary" } ?? 0
        var size = Self.cursorSizes.firstIndex(of: (Int(sizeText ?? "") ?? 0) / DisplayScale.factor) ?? 0

        let top = y, listWidth = 260
        let list = place(FormList(PixelRect(x: Self.left, y: top, width: listWidth, height: 148), themes.map(\.title)))
        list.selected = [theme]
        let preview = place(FormCanvas(PixelRect(x: Self.left + listWidth + 14, y: top, width: Self.contentWidth - listWidth - 34, height: 148)))
        var pictures = Self.pictures(of: themes[theme], size: Self.cursorSizes[size])
        preview.onDraw = { [unowned preview] context, _ in
            let frame = preview.frame, style = ControlStyle.standard, columns = 3
            CairoDrawing.fill(context, frame, style.fieldBorder)
            CairoDrawing.fill(context, frame.insetBy(1, 1), style.fieldFill)
            let cell = (width: frame.width / columns, height: frame.height / columns)
            for (index, picture) in pictures.enumerated() {
                guard let surface = ArgbSurface.make(width: picture.width, height: picture.height, fill: { row, pixels in
                    for column in 0..<picture.width { pixels[column] = picture.pixels[row * picture.width + column] }
                }) else { continue }
                cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
                let (width, height) = CairoDrawing.imageSize(surface)
                // Large ones are shown smaller, to stay in their cell.
                let scale = min(1, min(Double(cell.width - 6) / width, Double(cell.height - 4) / height))
                cairo_save(context)
                cairo_translate(context, Double(frame.x + index % columns * cell.width) + (Double(cell.width) - width * scale) / 2,
                                Double(frame.y + index / columns * cell.height) + (Double(cell.height) - height * scale) / 2)
                cairo_scale(context, scale, scale)
                cairo_set_source_surface(context, surface, 0, 0)
                cairo_paint(context)
                cairo_restore(context)
                cairo_surface_destroy(surface)
            }
        }
        y = top + 160
        let apply = { [app, unowned preview] in
            pictures = Self.pictures(of: themes[theme], size: Self.cursorSizes[size])
            preview.redraw()
            app.setCursor(theme: themes[theme].id, size: Self.cursorSizes[size])
        }
        list.onChange = { [unowned list] _ in
            guard let row = list.selected.first else { return }
            theme = row
            apply()
        }
        option("Size", ["Automatic"] + Self.cursorSizes.dropFirst().map { "\($0) pixels" }, selected: size) {
            size = $0
            apply()
        }
        paragraph("The desktop changes at once; programs that run already keep their cursors until they start again. "
            + "Themes in ~/.local/share/icons are found too.")
        mouseButton()
    }

    private func mouseButton() {
        buttons([("Mouse settings…", { [app] in app.style("mouse") })])
    }

    private static func pictures(of theme: CursorTheme, size: Int) -> [XcursorFile.Image] {
        previewCursors.compactMap { names in
            theme.file(names).flatMap { FileManager.default.contents(atPath: $0) }.flatMap { XcursorFile($0) }?
                .image(size: (size == 0 ? 24 : size) * DisplayScale.factor)
        }
    }
}
