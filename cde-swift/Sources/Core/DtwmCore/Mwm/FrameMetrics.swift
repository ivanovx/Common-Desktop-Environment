import Foundation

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
