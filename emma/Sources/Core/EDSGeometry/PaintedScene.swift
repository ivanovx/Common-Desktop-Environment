/// What a window shows, as a list of parts from the back to the front.
///
/// A program describes the whole window each time something may have changed;
/// comparing the description with the previous one tells which pixels are
/// out of date. So nobody has to report what a change affects, and a
/// description that comes out the same paints nothing.
///
/// A part must be painted from its frame and its look alone.
public struct PaintedScene<Look: Hashable> {
    public typealias Part = ScenePart<Look>

    public private(set) var parts: [Part] = []
    /// More separate rectangles than this are painted as one box.
    private let limit: Int
    /// The pixels do not follow `parts`: everything is to be painted.
    private var isStale = true
    private var stale: [PixelRect] = []

    public init(limit: Int = 8) { self.limit = limit }

    /// The buffer is new or its contents are lost.
    public mutating func invalidate() { isStale = true }

    /// The pixels of `rect` are lost, or something outside the looks changed there.
    public mutating func invalidate(_ rect: PixelRect) { stale.append(rect) }

    /// Replaces the description and returns the rectangles to paint again,
    /// inside `bounds`. They do not overlap.
    public mutating func update(to new: [Part], in bounds: PixelRect) -> [PixelRect] {
        let old = parts
        parts = new
        defer {
            isStale = false
            stale.removeAll(keepingCapacity: true)
        }
        if isStale { return bounds.isEmpty ? [] : [bounds] }

        var damage = DamageRegion(limit: limit)
        for rect in stale { damage.add(rect.intersection(bounds)) }
        Self.compare(old, new) { damage.add($0.rect.intersection(bounds)) }
        return damage.rects
    }

    /// Like `update(to:in:)` when the description differs mostly by `move`:
    /// what moved along keeps its pixels. A wrong `move` costs time only.
    ///
    /// `isUniform` tells the looks that are the same at every pixel, such as
    /// a plain background: they stay where they are.
    public mutating func update(to new: [Part], in bounds: PixelRect, moving move: SceneShift,
                                isUniform: (Look) -> Bool) -> SceneDamage {
        let shift = SceneShift(move.area.intersection(bounds), by: move.dy)
        guard !isStale, shift.isUseful else { return SceneDamage(shift: nil, rects: update(to: new, in: bounds)) }
        let old = parts, area = shift.area, kept = shift.kept
        parts = new
        defer { stale.removeAll(keepingCapacity: true) }

        // Apart from each other: a strip and a scroll bar next to it would
        // become one large box.
        var inside = DamageRegion(limit: limit), outside = DamageRegion(limit: limit)
        for strip in area.subtracting(kept) { inside.add(strip) }
        for rect in stale {
            inside.add(rect.intersection(area))
            inside.add(rect.intersection(area).movedDown(by: shift.dy).intersection(area))
            outside.add(rect.intersection(bounds))
        }
        func remaining(_ part: Part, movedBy dy: Int) -> Part? {
            let dy = part.rect.contains(area) && isUniform(part.look) ? 0 : dy
            let rect = part.rect.movedDown(by: dy).intersection(kept)
            return rect.isEmpty ? nil : Part(part.frame.movedDown(by: dy), part.look, visible: rect)
        }
        Self.compare(old.compactMap { remaining($0, movedBy: shift.dy) }, new.compactMap { remaining($0, movedBy: 0) }) {
            inside.add($0.rect)
        }
        Self.compare(old.filter { !area.contains($0.rect) }, new.filter { !area.contains($0.rect) }) {
            outside.add($0.rect.intersection(bounds))
        }
        return SceneDamage(shift: shift, rects: inside.rects + outside.rects.flatMap { $0.subtracting(area) })
    }

    /// Calls `paint` for the parts that have pixels in `damage`, from the
    /// back to the front, with the areas to paint. Painting must be clipped
    /// to them: then no part can leave pixels that the others do not know of.
    public func forEachPart(in damage: [PixelRect], paint: (Part, [PixelRect]) -> Void) {
        guard !damage.isEmpty else { return }
        for part in parts {
            let areas = damage.compactMap { rect -> PixelRect? in
                let area = rect.intersection(part.rect)
                return area.isEmpty ? nil : area
            }
            if !areas.isEmpty { paint(part, areas) }
        }
    }

    /// Calls `changed` for every part that is only in one of the lists, or
    /// that is above other parts than before.
    private static func compare(_ old: [Part], _ new: [Part], changed: (Part) -> Void) {
        // Most updates change one part in the middle.
        let shorter = min(old.count, new.count)
        var start = 0
        while start < shorter, old[start] == new[start] { start += 1 }
        var tail = 0
        while tail < shorter - start, old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
        let before = old[start..<(old.count - tail)], after = new[start..<(new.count - tail)]
        if before.isEmpty || after.isEmpty || (before.count == 1 && after.count == 1) {
            before.forEach(changed)
            after.forEach(changed)
            return
        }

        let kept = Set(before).intersection(after)
        for part in before where !kept.contains(part) { changed(part) }
        for part in after where !kept.contains(part) { changed(part) }
        let order = before.filter(kept.contains), newOrder = after.filter(kept.contains)
        if order != newOrder { kept.forEach(changed) }
    }
}
