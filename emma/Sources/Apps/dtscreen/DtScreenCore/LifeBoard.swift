/// Conway's rules. The edges of the board touch each other.
struct LifeBoard {
    let columns: Int, rows: Int
    private(set) var alive: [Bool]

    init(columns: Int, rows: Int) {
        (self.columns, self.rows) = (columns, rows)
        alive = Array(repeating: false, count: columns * rows)
    }

    /// Cells outside of the board are left out.
    mutating func set(column: Int, row: Int) {
        if (0..<columns).contains(column), (0..<rows).contains(row) { alive[row * columns + column] = true }
    }

    func next() -> LifeBoard {
        var board = self
        for row in 0..<rows {
            let above = (row + rows - 1) % rows * columns, here = row * columns, below = (row + 1) % rows * columns
            for column in 0..<columns {
                let left = (column + columns - 1) % columns, right = (column + 1) % columns
                var neighbors = 0
                for line in [above, here, below] {
                    if alive[line + left] { neighbors += 1 }
                    if alive[line + right] { neighbors += 1 }
                }
                if alive[above + column] { neighbors += 1 }
                if alive[below + column] { neighbors += 1 }
                board.alive[here + column] = neighbors == 3 || (neighbors == 2 && alive[here + column])
            }
        }
        return board
    }
}
