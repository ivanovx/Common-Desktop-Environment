/// What to do for a window to show its new description: move the pixels of
/// `shift`, then paint `rects`, then copy `presented` to the screen.
public struct SceneDamage: Equatable, Sendable {
    public let shift: SceneShift?
    /// They do not overlap.
    public let rects: [PixelRect]

    public var isEmpty: Bool { shift == nil && rects.isEmpty }

    /// The rectangles where a pixel can have changed.
    public var presented: [PixelRect] {
        guard let shift else { return rects }
        return [shift.area] + rects.filter { !$0.intersects(shift.area) }
    }
}
