public struct IconPlacementGrid: Sendable {
    public enum Primary: String, Sendable {
        case left
        case right
        case top
        case bottom
    }

    public let primary: Primary
    public let secondaryRight: Bool
    public let secondaryBottom: Bool
    public let columns: Int
    public let rows: Int
    public var totalPlaces: Int { columns * rows }
    public let cellWidth: Int
    public let cellHeight: Int
    public let margin: Int
    public let occupied: Set<Int>

    public init(
        resource: String,
        width: Int,
        height: Int,
        iconWidth: Int = 72,
        iconHeight: Int = 74,
        margin: Int = 2,
        occupied: Set<Int> = []
    ) {
        let words = resource.lowercased().split(whereSeparator: \.isWhitespace)
        primary = words.first.flatMap { Primary(rawValue: String($0)) } ?? .left
        secondaryRight = (primary == .top || primary == .bottom) && words.contains("right")
        secondaryBottom = (primary == .left || primary == .right) && !words.contains("top")
        self.margin = max(0, margin)
        self.occupied = occupied
        cellWidth = max(iconWidth + 8, iconWidth + 2 * self.margin)
        cellHeight = max(iconHeight + 8, iconHeight + 2 * self.margin)
        columns = max(1, max(0, width - self.margin * 2) / cellWidth)
        rows = max(1, max(0, height - self.margin * 2) / cellHeight)
    }

    public func nextFreePlace() -> Int {
        var place = 0
        while occupied.contains(place) { place += 1 }
        return place
    }

    /// Converts the same grid coordinates used by `position(for:)` back to a
    /// place index, matching the CDE WmIPlace position conversion.
    public func place(atX x: Int, y: Int) -> Int? {
        let localX = x - margin
        let localY = y - margin
        guard localX >= 0, localY >= 0 else { return nil }
        var column = localX / cellWidth
        var row = localY / cellHeight
        guard column < columns, row < rows else { return nil }

        switch primary {
        case .left, .right:
            if primary == .right { column = columns - column - 1 }
            if secondaryBottom { row = rows - row - 1 }
            return row * columns + column
        case .top, .bottom:
            if primary == .bottom { row = rows - row - 1 }
            if secondaryRight { column = columns - column - 1 }
            return column * rows + row
        }
    }

    /// Finds the first free cell at the requested point, then searches the
    /// Motif primary and secondary directions at half-icon and half-cell steps.
    public func nearestFreePlace(
        x: Int,
        y: Int,
        iconWidth: Int = 72,
        iconHeight: Int = 74,
        clip: (x: Int, y: Int, width: Int, height: Int)? = nil
    ) -> Int? {
        if let place = place(atX: x, y: y), !occupied.contains(place) { return place }

        let primaryIsHorizontal = primary == .left || primary == .right
        let primarySign = (primary == .left || primary == .top) ? -1 : 1
        let secondarySign = secondaryBottom || secondaryRight ? 1 : -1
        let directions: [(Int, Int)] = primaryIsHorizontal
            ? [(primarySign, 0), (-primarySign, 0), (0, secondarySign), (0, -secondarySign)]
            : [(0, primarySign), (0, -primarySign), (secondarySign, 0), (-secondarySign, 0)]
        let distances = [(max(1, iconWidth / 2), max(1, iconHeight / 2)),
                         (max(1, cellWidth / 2), max(1, cellHeight / 2))]

        for distance in distances {
            for (dx, dy) in directions {
                let candidateX = x + dx * distance.0
                let candidateY = y + dy * distance.1
                if let clip,
                   candidateX < clip.x || candidateY < clip.y
                    || candidateX > clip.x + clip.width - iconWidth
                    || candidateY > clip.y + clip.height - iconHeight {
                    return nil
                }
                if let place = place(atX: candidateX, y: candidateY), !occupied.contains(place) {
                    return place
                }
            }
        }
        return nil
    }

    public func position(for place: Int) -> (x: Int, y: Int) {
        switch primary {
        case .left, .right:
            var column = place % columns
            var row = place / columns
            if row >= rows { row %= rows }
            if primary == .right { column = columns - column - 1 }
            if secondaryBottom { row = rows - row - 1 }
            return (margin + column * cellWidth, margin + row * cellHeight)
        case .top, .bottom:
            var row = place % rows
            var column = place / rows
            if column >= columns { column %= columns }
            if primary == .bottom { row = rows - row - 1 }
            if secondaryRight { column = columns - column - 1 }
            return (margin + column * cellWidth, margin + row * cellHeight)
        }
    }
}
