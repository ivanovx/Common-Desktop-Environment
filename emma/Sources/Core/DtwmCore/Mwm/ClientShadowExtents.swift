/// The invisible margin (_GTK_FRAME_EXTENTS) a client-decorated window keeps
/// around its visible part for the shadow.
public struct ClientShadowExtents: Equatable, Sendable {
    public var left: Int
    public var right: Int
    public var top: Int
    public var bottom: Int

    public init(left: Int, right: Int, top: Int, bottom: Int) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
    }

    public static let zero = ClientShadowExtents(left: 0, right: 0, top: 0, bottom: 0)
    public var isZero: Bool { self == .zero }

    /// The window rectangle whose visible part covers `visible`.
    public func around(_ visible: FrameRect) -> FrameRect {
        FrameRect(x: visible.x - left, y: visible.y - top,
                  width: visible.width + left + right, height: visible.height + top + bottom)
    }
}
