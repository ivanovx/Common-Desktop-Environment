import CX11
import DtwmCore
import MotifTheme

/// Everything that determines how one frame looks. Two equal keys produce
/// identical pixels, so a raster is only redrawn when its key changes.
struct DecorationKey: Equatable {
    let frameWidth: Int
    let frameHeight: Int
    let clientX: Int
    let clientY: Int
    let clientWidth: Int
    let clientHeight: Int
    let title: String
    let active: Bool
    let pressed: FrameControl?
    let metrics: FrameMetrics
    let hasBorder: Bool
    let hasTitle: Bool
    let controls: [FrameControl]
    let palette: WindowPalette
    let body: RGBColor
    let icon: TitleIcon?
    let maximized: Bool
    /// The top corners are cut by the frame's bounding shape.
    let roundedCorners: Bool
}
