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
