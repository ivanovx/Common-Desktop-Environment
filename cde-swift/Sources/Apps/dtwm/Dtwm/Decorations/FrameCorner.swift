import MotifX11

/// Shape of the rounded top corners of a frame. The server clips the window
/// to it (SHAPE) and the painter strokes the frame edge along it.
enum FrameCorner {
    /// Pixels cut from each end of the first rows, top to bottom.
    static let insets = DisplayScale.factor == 1 ? [5, 3, 2, 1, 1] : [10, 7, 6, 5, 4, 3, 2, 2, 1, 1]
    static let radius = 6.0
}
