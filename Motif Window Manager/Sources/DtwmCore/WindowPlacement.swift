public struct WindowPlacement: Sendable {
    public enum Policy: Sendable {
        case cascade
        case interactive
    }

    public let screenWidth: Int
    public let screenHeight: Int
    public let margin: Int

    public init(screenWidth: Int, screenHeight: Int, margin: Int = 24) {
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.margin = margin
    }

    public func cascade(
        width: Int,
        height: Int,
        occupied: [FrameRect],
        step: Int = 28
    ) -> FrameRect {
        let maximumX = max(margin, screenWidth - width - margin)
        let maximumY = max(margin, screenHeight - height - margin)
        let variants = occupied.count + 1
        for attempt in 0..<max(1, variants) {
            let x = min(maximumX, margin + attempt * step)
            let y = min(maximumY, margin + attempt * step)
            let candidate = FrameRect(x: x, y: y, width: width, height: height)
            if occupied.allSatisfy({ !overlaps(candidate, $0) }) { return candidate }
        }
        let offset = occupied.count * step
        return FrameRect(
            x: margin + offset % max(1, maximumX - margin + 1),
            y: margin + offset % max(1, maximumY - margin + 1),
            width: width,
            height: height
        )
    }

    private func overlaps(_ left: FrameRect, _ right: FrameRect) -> Bool {
        left.x < right.maxX && left.maxX > right.x
            && left.y < right.maxY && left.maxY > right.y
    }
}
