/// The window and the settings of a saver.
public struct Scene: Sendable {
    public var width: Int, height: Int
    /// Colours in the ramp; 0 draws in black and white.
    public var colors: Int
    /// Bees, worms, rockets, points...: each saver counts something else.
    public var count: Int

    public init(width: Int, height: Int, colors: Int, count: Int) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.colors = colors > 2 ? colors : 0
        self.count = max(1, count)
    }

    func ink(_ index: Int) -> Ink { colors > 0 ? .color(index % colors) : .white }
    func box(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Box { Box(Point(x, y), width, height) }
}
