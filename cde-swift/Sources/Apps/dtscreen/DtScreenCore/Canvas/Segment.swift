public struct Segment: Equatable, Sendable {
    public var from: Point, to: Point
    public init(_ from: Point, _ to: Point) { (self.from, self.to) = (from, to) }
}
