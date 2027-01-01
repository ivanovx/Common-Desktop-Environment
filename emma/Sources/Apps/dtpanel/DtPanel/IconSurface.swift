import CCairo
import EDSImages
import DtPanelCore
import Foundation
import MotifGraphics

/// Decoded icon as a premultiplied Cairo surface: converted once, then
/// composited over whatever the panel has painted below it.
final class IconSurface {
    let surface: OpaquePointer
    let width: Int
    let height: Int

    init?(_ image: RGBAImage) {
        guard let surface = ArgbSurface.make(image) else { return nil }
        self.surface = surface
        width = image.width
        height = image.height
    }

    deinit { cairo_surface_destroy(surface) }
}
