public struct Box: Equatable, Sendable {
    public var origin: Point, width: UInt16, height: UInt16
    public init(_ origin: Point, _ width: Int, _ height: Int) {
        self.origin = origin
        (self.width, self.height) = (UInt16(clamping: width), UInt16(clamping: height))
    }
}
