import Foundation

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
