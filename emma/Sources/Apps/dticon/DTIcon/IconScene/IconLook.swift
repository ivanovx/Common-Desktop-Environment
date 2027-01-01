import EDSImages
import MotifGraphics

/// How one part of the editor window looks: everything that its painting
/// depends on. See `PaintedScene`.
enum IconLook: Hashable {
    case background
    case menuBar
    case toolbar
    case action(icon: String, label: String)
    case toolPanel
    case tool(String, isActive: Bool)
    case label(String, size: Double)
    case swatch(RGBA, isActive: Bool)
    case customColor
    case canvas
    case tile(PixelTile)
    case grid(scale: Int)
    case selection
    /// The line being drawn, through the middle of these pixels.
    case path([ScreenPoint], color: RGBA, width: Int)
    case hotSpot
    case prompt(String)
    case status(String)
}
