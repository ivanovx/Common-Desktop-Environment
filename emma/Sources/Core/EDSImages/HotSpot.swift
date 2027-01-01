/// The pixel of a cursor that points.
public struct HotSpot: Equatable, Sendable {
    public var x: Int, y: Int
    public init(x: Int, y: Int) { self.x = x; self.y = y }
}
