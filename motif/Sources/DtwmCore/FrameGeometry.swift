public struct FrameRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = max(width, 1)
        self.height = max(height, 1)
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
}

public enum FrameControl: CaseIterable, Equatable, Sendable {
    case minimize
    case maximize
    case close
}

public struct FrameMetrics: Equatable, Sendable {
    public var border: Int
    public var resizeBorder: Int
    public var titleHeight: Int
    public var controlDiameter: Int
    public var controlGap: Int
    public var controlInset: Int

    public init(
        border: Int = 4,
        resizeBorder: Int? = nil,
        titleHeight: Int = 30,
        controlDiameter: Int = 15,
        controlGap: Int = 5,
        controlInset: Int = 8
    ) {
        self.border = max(border, 0)
        self.resizeBorder = max(resizeBorder ?? border, 0)
        self.titleHeight = max(titleHeight, 0)
        self.controlDiameter = max(controlDiameter, 1)
        self.controlGap = max(controlGap, 0)
        self.controlInset = max(controlInset, 0)
    }
}

public struct FrameLayout: Equatable, Sendable {
    public let clientWidth: Int
    public let clientHeight: Int
    public let metrics: FrameMetrics

    public init(clientWidth: Int, clientHeight: Int, metrics: FrameMetrics = FrameMetrics()) {
        self.clientWidth = max(clientWidth, 1)
        self.clientHeight = max(clientHeight, 1)
        self.metrics = metrics
    }

    public var frameWidth: Int { clientWidth + metrics.border * 2 }
    public var frameHeight: Int { clientHeight + metrics.titleHeight + metrics.border * 2 }
    public var clientX: Int { metrics.border }
    public var clientY: Int { metrics.border + metrics.titleHeight }

    public func controlRect(_ control: FrameControl) -> FrameRect {
        let index: Int
        switch control {
        case .minimize: index = 2
        case .maximize: index = 1
        case .close: index = 0
        }
        let size = metrics.controlDiameter
        let step = size + metrics.controlGap
        let right = frameWidth - metrics.border - metrics.controlInset
        return FrameRect(
            x: right - size - index * step,
            y: metrics.border + (metrics.titleHeight - size) / 2,
            width: size,
            height: size
        )
    }

    public func control(at x: Int, y: Int) -> FrameControl? {
        for control in FrameControl.allCases.reversed() {
            let rect = controlRect(control)
            if x >= rect.x, x < rect.maxX, y >= rect.y, y < rect.maxY {
                return control
            }
        }
        return nil
    }
}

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
