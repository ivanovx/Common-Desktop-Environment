import EDSGeometry

/// Where the buttons of the open windows go in the panel: in one row of tall
/// buttons while they fit, in two rows of low ones after that.
public struct WindowButtonGrid: Equatable, Sendable {
    public let rows: Int
    public let columns: Int
    public let cellWidth: Int

    private static let comfortableWidth = 140, maximumWidth = 200

    public init(count: Int, width: Int) {
        rows = count * Self.comfortableWidth <= width ? 1 : 2
        columns = max(1, (count + rows - 1) / rows)
        cellWidth = max(3, min(Self.maximumWidth, width / columns))
    }

    /// The cell of button `index` when the first one starts at `x`. The
    /// button itself is one pixel smaller on every side.
    public func cell(_ index: Int, x: Int) -> PixelRect {
        let left = x + index / rows * cellWidth
        return rows == 1 ? PixelRect(x: left, y: 6, width: cellWidth, height: 34)
            : PixelRect(x: left, y: 1 + index % rows * 21, width: cellWidth, height: 22)
    }
}
