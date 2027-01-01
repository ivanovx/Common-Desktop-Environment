/// One part of a window: where it is and everything that decides how it is
/// painted there. Parts with equal looks in equal places have equal pixels.
public struct ScenePart<Look: Hashable>: Hashable {
    /// What the painting is laid out in.
    public let frame: PixelRect
    /// The pixels it may touch: less than the frame for a row that is half
    /// scrolled away, more for an outline that reaches past it.
    public let rect: PixelRect
    public let look: Look

    public init(_ frame: PixelRect, _ look: Look, visible rect: PixelRect? = nil) {
        self.frame = frame
        self.rect = rect ?? frame
        self.look = look
    }
}
