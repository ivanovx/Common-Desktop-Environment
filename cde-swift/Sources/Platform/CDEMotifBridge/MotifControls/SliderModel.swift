import CDEGeometry
import MotifGraphics

/// Value and thumb of a horizontal slider (XmScale).
public struct SliderModel: Equatable, Sendable {
    public let range: ClosedRange<Int>
    public private(set) var value: Int

    public init(range: ClosedRange<Int>, value: Int) {
        self.range = range
        self.value = min(max(value, range.lowerBound), range.upperBound)
    }

    /// What Page Up and a click beside the thumb change: a tenth.
    public var page: Int { max(1, (range.upperBound - range.lowerBound) / 10) }

    /// False when the value stays the same.
    @discardableResult
    public mutating func set(_ new: Int) -> Bool {
        let new = min(max(new, range.lowerBound), range.upperBound)
        defer { value = new }
        return new != value
    }

    public func thumb(in track: PixelRect, length: Int) -> PixelRect {
        let free = max(0, track.width - length), steps = range.upperBound - range.lowerBound
        let offset = steps == 0 ? 0 : (free * (value - range.lowerBound) + steps / 2) / steps
        return PixelRect(x: track.x + offset, y: track.y, width: min(length, track.width), height: track.height)
    }

    /// The value for a thumb whose left edge is at `x`.
    public func value(forThumbAt x: Int, in track: PixelRect, length: Int) -> Int {
        let free = track.width - length, steps = range.upperBound - range.lowerBound
        guard free > 0 else { return value }
        return range.lowerBound + (min(max(x - track.x, 0), free) * steps + free / 2) / free
    }
}
