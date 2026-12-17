import Foundation

public struct ResizeEdges: Equatable, Sendable {
    public let left: Bool
    public let right: Bool
    public let top: Bool
    public let bottom: Bool

    public init(left: Bool, right: Bool, top: Bool, bottom: Bool) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
    }
}
