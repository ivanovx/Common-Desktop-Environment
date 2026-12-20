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

/// Rows, selection and scroll position of a list (XmList).
public struct ListModel: Equatable, Sendable {
    public enum Policy: Sendable {
        /// A click selects one row (XmBROWSE_SELECT).
        case single
        /// A click turns a row on or off (XmMULTIPLE_SELECT). The last
        /// selected row cannot be turned off.
        case multiple
    }

    public private(set) var items: [String]
    public private(set) var selected: Set<Int> = []
    /// The row with the keyboard focus.
    public private(set) var cursor = 0
    /// The first visible row.
    public private(set) var top = 0
    public private(set) var visibleRows: Int
    public let policy: Policy

    public init(items: [String], visibleRows: Int, policy: Policy = .single) {
        self.items = items
        self.visibleRows = max(1, visibleRows)
        self.policy = policy
    }

    public mutating func resize(visibleRows: Int) {
        self.visibleRows = max(1, visibleRows)
        top = min(top, maximumTop)
    }

    public var maximumTop: Int { max(0, items.count - visibleRows) }

    public mutating func replace(_ items: [String], selected: Set<Int> = []) {
        self.items = items
        select(selected)
    }

    /// Selects without a click; unknown rows are left out.
    public mutating func select(_ rows: Set<Int>) {
        selected = rows.filter { items.indices.contains($0) }
        if policy == .single, let first = selected.min() { selected = [first] }
        cursor = selected.min() ?? min(cursor, max(0, items.count - 1))
        top = min(top, maximumTop)
        reveal(cursor)
    }

    /// What a click or Space does with a row. True when the selection changed.
    public mutating func activate(_ row: Int) -> Bool {
        guard items.indices.contains(row) else { return false }
        let old = selected
        cursor = row
        switch policy {
        case .single: selected = [row]
        case .multiple:
            if !selected.contains(row) { selected.insert(row) } else if selected.count > 1 { selected.remove(row) }
        }
        reveal(row)
        return selected != old
    }

    /// Arrow keys. In a single selection list the selection goes along.
    public mutating func move(by distance: Int) -> Bool {
        guard !items.isEmpty else { return false }
        let row = min(max(cursor + distance, 0), items.count - 1)
        if policy == .single { return activate(row) }
        cursor = row
        reveal(row)
        return false
    }

    public mutating func scroll(to row: Int) { top = min(max(row, 0), maximumTop) }

    public mutating func reveal(_ row: Int) {
        if row < top { scroll(to: row) } else if row >= top + visibleRows { scroll(to: row - visibleRows + 1) }
    }

    /// The thumb of the scroll bar; nil when every row is visible.
    public func thumb(in bar: PixelRect) -> PixelRect? {
        guard maximumTop > 0 else { return nil }
        let height = min(bar.height, max(16, bar.height * visibleRows / items.count))
        return PixelRect(x: bar.x, y: bar.y + (bar.height - height) * top / maximumTop, width: bar.width, height: height)
    }

    /// The first row for a thumb whose upper edge is at `y`.
    public func top(forThumbAt y: Int, in bar: PixelRect) -> Int {
        guard let thumb = thumb(in: bar), bar.height > thumb.height else { return 0 }
        let free = bar.height - thumb.height
        return (min(max(y - bar.y, 0), free) * maximumTop + free / 2) / free
    }
}
