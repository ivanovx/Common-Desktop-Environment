public protocol Canvas: AnyObject {
    /// Everything black.
    func clear()
    func points(_ points: [Point], _ ink: Ink)
    func segments(_ segments: [Segment], _ ink: Ink)
    func boxes(_ boxes: [Box], _ ink: Ink)
    /// The other pixels of the bitmap become black.
    func bitmap(_ bitmap: Bitmap, at point: Point, _ ink: Ink)
}

/// The nearest pixel; far away ones stay far away.
func pixel(_ value: Double) -> Int { value.isFinite ? Int(min(max(value, -100_000), 100_000)) : 100_000 }
