/// Accumulates damaged areas of a widget until the next commit.
///
/// Rectangles that overlap or touch are merged into their bounding box, so
/// a pressed button and its focus ring become one repaint. Separate ones are
/// kept apart (a menu hover damages two rows far apart) up to `limit`;
/// beyond that everything is merged into one box.
public struct DamageRegion {
    public private(set) var rects: [PixelRect] = []
    private let limit: Int

    public init(limit: Int = 4) { self.limit = limit }

    public var isEmpty: Bool { rects.isEmpty }

    /// Bounding box of all damage.
    public var bounds: PixelRect { rects.reduce(PixelRect.zero) { $0.union($1) } }

    public mutating func add(_ rect: PixelRect) {
        guard !rect.isEmpty else { return }
        var merged = rect
        // A union can reach rectangles the original did not: repeat until
        // nothing more touches.
        var changed = true
        while changed {
            changed = false
            for index in rects.indices.reversed() where merged.touches(rects[index]) {
                merged = merged.union(rects.remove(at: index))
                changed = true
            }
        }
        rects.append(merged)
        if rects.count > limit { rects = [bounds] }
    }

    public mutating func removeAll() { rects.removeAll(keepingCapacity: true) }
}
