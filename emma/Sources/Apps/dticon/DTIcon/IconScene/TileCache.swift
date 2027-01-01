import EDSGeometry
import EDSImages
import MotifGraphics

/// The tiles of the icon as last described: cut again only when the icon
/// or its place in the window changes, and not on every pointer motion.
struct TileCache {
    private var pixels: [RGBA] = []
    private var width = 0
    private var place = (scale: 0, x: 0, y: 0)
    private var parts: [IconPart] = []

    mutating func tiles(of document: IconDocument, at place: (scale: Int, x: Int, y: Int)) -> [IconPart] {
        if width == document.width, self.place == place, pixels == document.pixels { return parts }
        (pixels, width, self.place) = (document.pixels, document.width, place)
        let size = PixelTile.size, scale = place.scale
        parts.removeAll(keepingCapacity: true)
        for top in stride(from: 0, to: document.height, by: size) {
            for left in stride(from: 0, to: document.width, by: size) {
                let columns = min(size, document.width - left), rows = min(size, document.height - top)
                var tile: [RGBA] = []
                tile.reserveCapacity(columns * rows)
                for y in top..<top + rows { tile += pixels[y * width + left..<y * width + left + columns] }
                parts.append(IconPart(
                    PixelRect(x: place.x + left * scale, y: place.y + top * scale, width: columns * scale, height: rows * scale),
                    .tile(PixelTile(pixels: tile, width: columns, scale: scale, isLight: (left / size + top / size) % 2 == 0))))
            }
        }
        return parts
    }
}
