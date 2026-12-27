import CCairo
import MotifGraphics

extension PixmapCanvas {
    /// Draws the icon over what is there.
    func draw(_ image: IconSurface, at x: Int, _ y: Int) {
        withCairo { context in
            cairo_set_source_surface(context, image.surface, Double(x), Double(y))
            cairo_paint(context)
        }
    }
}
