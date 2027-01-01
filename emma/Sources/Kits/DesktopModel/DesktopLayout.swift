import Foundation

/// Where the icons of the desktop sit, in whole grid cells.
///
/// Every icon has its own cell. Icons without a place are filled in from
/// the top-left corner downwards; placed icons keep their cell until the
/// user moves them, also when other icons come and go.
public struct DesktopLayout: Equatable, Sendable {
    public struct Cell: Hashable, Codable, Sendable {
        public var column: Int
        public var row: Int
        public init(column: Int, row: Int) {
            self.column = column
            self.row = row
        }
    }

    public private(set) var columns: Int
    public private(set) var rows: Int
    public private(set) var cells: [String: Cell]

    public init(columns: Int, rows: Int, cells: [String: Cell] = [:]) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        self.cells = cells
    }

    /// Makes the layout hold exactly `names`.
    public mutating func update(names: [String], columns: Int? = nil, rows: Int? = nil) {
        self.columns = max(1, columns ?? self.columns)
        self.rows = max(1, rows ?? self.rows)
        var placed: [String: Cell] = [:]
        var taken = Set<Cell>()
        for name in names {
            guard let cell = cells[name], isInside(cell), taken.insert(cell).inserted else { continue }
            placed[name] = cell
        }
        for name in names where placed[name] == nil {
            let cell = firstFree(taken)
            taken.insert(cell)
            placed[name] = cell
        }
        cells = placed
    }

    /// Moves a group by whole cells. The group keeps its shape where it
    /// can; an icon whose new cell is occupied or outside goes to the
    /// nearest free one.
    public mutating func move(_ names: [String], columns deltaColumn: Int, rows deltaRow: Int) {
        let moving = names.filter { cells[$0] != nil }
        let group = Set(moving)
        guard !group.isEmpty, deltaColumn != 0 || deltaRow != 0 else { return }
        var taken = Set(cells.filter { !group.contains($0.key) }.values)
        for name in moving {
            let cell = cells[name]!
            let wanted = Cell(column: max(0, min(columns - 1, cell.column + deltaColumn)),
                              row: max(0, min(rows - 1, cell.row + deltaRow)))
            let target = nearestFree(to: wanted, taken)
            taken.insert(target)
            cells[name] = target
        }
    }

    /// Puts newly arrived icons near the place they were dropped or pasted at.
    public mutating func place(_ names: [String], near cell: Cell) {
        let group = Set(names)
        var taken = Set(cells.filter { !group.contains($0.key) }.values)
        for name in names {
            let target = nearestFree(to: cell, taken)
            taken.insert(target)
            cells[name] = target
        }
    }

    /// "Arrange icons": packs `names` in order, column by column.
    public mutating func arrange(_ names: [String]) {
        cells = [:]
        update(names: names)
    }

    public mutating func rename(_ old: String, to new: String) {
        if let cell = cells.removeValue(forKey: old) { cells[new] = cell }
    }

    public func name(at cell: Cell) -> String? { cells.first { $0.value == cell }?.key }

    /// The next icon in a direction, for the arrow keys.
    public func neighbour(of name: String, columns dx: Int, rows dy: Int) -> String? {
        guard let from = cells[name] else { return nil }
        var best: (name: String, score: Int)?
        for (other, cell) in cells where other != name {
            let x = cell.column - from.column, y = cell.row - from.row
            let forward = x * dx + y * dy
            guard forward > 0 else { continue }
            let sideways = abs(x * dy) + abs(y * dx)
            let score = forward + sideways * 3
            if best == nil || score < best!.score || (score == best!.score && other < best!.name) {
                best = (other, score)
            }
        }
        return best?.name
    }

    private func isInside(_ cell: Cell) -> Bool {
        (0..<columns).contains(cell.column) && (0..<rows).contains(cell.row)
    }

    private func firstFree(_ taken: Set<Cell>) -> Cell {
        for column in 0..<columns {
            for row in 0..<rows {
                let cell = Cell(column: column, row: row)
                if !taken.contains(cell) { return cell }
            }
        }
        // More icons than cells: continue past the right edge, still unique.
        var column = columns
        while true {
            for row in 0..<rows {
                let cell = Cell(column: column, row: row)
                if !taken.contains(cell) { return cell }
            }
            column += 1
        }
    }

    private func nearestFree(to wanted: Cell, _ taken: Set<Cell>) -> Cell {
        var best: (cell: Cell, distance: Int)?
        for column in 0..<columns {
            for row in 0..<rows {
                let cell = Cell(column: column, row: row)
                guard !taken.contains(cell) else { continue }
                let distance = (column - wanted.column) * (column - wanted.column)
                    + (row - wanted.row) * (row - wanted.row)
                if best == nil || distance < best!.distance { best = (cell, distance) }
            }
        }
        return best?.cell ?? firstFree(taken)
    }
}
