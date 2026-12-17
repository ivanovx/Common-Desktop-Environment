/// Integer rectangle in window pixels (damage regions, hit testing).
public struct PixelRect: Equatable, Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let zero = PixelRect(x: 0, y: 0, width: 0, height: 0)

    public var isEmpty: Bool { width <= 0 || height <= 0 }
    public var maxX: Int { x + width }
    public var maxY: Int { y + height }

    public func contains(x px: Int, y py: Int) -> Bool {
        px >= x && py >= y && px < maxX && py < maxY
    }

    public func intersection(_ other: PixelRect) -> PixelRect {
        let left = max(x, other.x)
        let top = max(y, other.y)
        let right = min(maxX, other.maxX)
        let bottom = min(maxY, other.maxY)
        guard right > left, bottom > top else { return .zero }
        return PixelRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public func union(_ other: PixelRect) -> PixelRect {
        if isEmpty { return other }
        if other.isEmpty { return self }
        let left = min(x, other.x)
        let top = min(y, other.y)
        return PixelRect(x: left, y: top, width: max(maxX, other.maxX) - left, height: max(maxY, other.maxY) - top)
    }

    public func insetBy(_ dx: Int, _ dy: Int) -> PixelRect {
        PixelRect(x: x + dx, y: y + dy, width: width - dx * 2, height: height - dy * 2)
    }
}

/// Accumulates damaged areas of a widget until the next commit. Few, small
/// rectangles are kept apart (a menu hover damages two rows far apart);
/// beyond that they are merged into their bounding box.
public struct DamageRegion {
    public private(set) var rects: [PixelRect] = []
    private let limit: Int

    public init(limit: Int = 4) { self.limit = limit }

    public var isEmpty: Bool { rects.isEmpty }

    public mutating func add(_ rect: PixelRect) {
        guard !rect.isEmpty else { return }
        if rects.contains(where: { $0.intersection(rect) == rect }) { return }
        rects.removeAll { rect.intersection($0) == $0 }
        rects.append(rect)
        if rects.count > limit {
            rects = [rects.reduce(PixelRect.zero) { $0.union($1) }]
        }
    }

    public mutating func removeAll() { rects.removeAll(keepingCapacity: true) }
}
