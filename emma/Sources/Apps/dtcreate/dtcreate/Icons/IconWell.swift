import CCairo
import EDSGeometry
import Foundation
import MotifControls
import MotifGraphics

/// The icon of an action or a datatype in its sizes, with "Find Set..."
/// and "Edit Icon..." under it.
final class IconWell {
    let canvas: FormCanvas
    var icon: String { didSet { canvas.redraw() } }
    private let sizes: [Int]
    private let shelf: IconShelf

    init(_ form: FormWindow, shelf: IconShelf, x: Int, y: Int, width: Int, sizes: [Int], icon: String,
         find: @escaping () -> Void, edit: @escaping () -> Void) {
        self.icon = icon
        self.sizes = sizes
        self.shelf = shelf
        canvas = form.add(FormCanvas(PixelRect(x: x, y: y, width: width, height: 64)))
        let half = (width - 10) / 2
        form.add(FormButton(PixelRect(x: x, y: y + 70, width: half, height: 25), "Find Set...", action: find))
        form.add(FormButton(PixelRect(x: x + half + 10, y: y + 70, width: half, height: 25), "Edit Icon...", action: edit))
        canvas.onDraw = { [unowned self] context, _ in draw(context) }
    }

    private func draw(_ context: OpaquePointer) {
        let frame = canvas.frame
        cairo_set_source_rgba(context, 0, 0, 0, 0.12)
        cairo_rectangle(context, Double(frame.x) + 0.5, Double(frame.y) + 0.5, Double(frame.width - 1), Double(frame.height - 1))
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        let total = sizes.reduce(0, +) + (sizes.count - 1) * 18
        var x = frame.x + (frame.width - total) / 2
        for size in sizes {
            let y = frame.y + (frame.height - size) / 2
            if let surface = shelf.surface(icon, size: size, loaded: { [weak self] in self?.canvas.redraw() }) {
                cairo_set_source_surface(context, surface, Double(x), Double(y))
                cairo_paint(context)
            }
            x += size + 18
        }
    }
}
