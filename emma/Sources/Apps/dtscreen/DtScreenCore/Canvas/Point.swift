public struct Point: Equatable, Sendable {
    public var x: Int16, y: Int16
    public init(_ x: Int, _ y: Int) { (self.x, self.y) = (Int16(clamping: x), Int16(clamping: y)) }
}
