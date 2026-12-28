/// The pixels of `area` move down by `dy` (up when negative), as when a
/// list is scrolled.
public struct SceneShift: Equatable, Sendable {
    public let area: PixelRect
    public let dy: Int

    public init(_ area: PixelRect, by dy: Int) {
        self.area = area
        self.dy = dy
    }

    /// Where pixels of the area are after the move. The rest of the area,
    /// a strip at its edge, has to be painted.
    var kept: PixelRect { area.intersection(area.movedDown(by: dy)) }

    var isUseful: Bool { dy != 0 && !kept.isEmpty }
}
