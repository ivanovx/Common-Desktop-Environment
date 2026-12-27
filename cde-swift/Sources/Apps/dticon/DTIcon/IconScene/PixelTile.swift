import CDEImages

/// A square of the icon: a stroke repaints only the tiles that it touches.
struct PixelTile: Hashable {
    /// Also the size of the squares that show through transparent pixels.
    static let size = 8

    var pixels: [RGBA]
    var width: Int
    var scale: Int
    /// The shade under transparent pixels.
    var isLight: Bool
}
