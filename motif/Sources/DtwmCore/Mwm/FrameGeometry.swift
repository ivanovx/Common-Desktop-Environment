import Foundation

public enum FrameGeometry {
    public static func resized(
        from original: FrameRect,
        deltaX: Int,
        deltaY: Int,
        edges: ResizeEdges,
        minimumWidth: Int = 120,
        minimumHeight: Int = 64
    ) -> FrameRect {
        var result = original
        if edges.left {
            let width = max(minimumWidth, original.width - deltaX)
            result.x = original.maxX - width
            result.width = width
        } else if edges.right {
            result.width = max(minimumWidth, original.width + deltaX)
        }
        if edges.top {
            let height = max(minimumHeight, original.height - deltaY)
            result.y = original.maxY - height
            result.height = height
        } else if edges.bottom {
            result.height = max(minimumHeight, original.height + deltaY)
        }
        return result
    }
}
