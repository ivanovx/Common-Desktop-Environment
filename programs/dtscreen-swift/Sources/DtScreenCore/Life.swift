// life.c: the Game of Life on a torus.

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

final class Life: Saver {
    private let scene: Scene, dice: Dice
    private let usesIcons: Bool
    private let cellWidth: Int, cellHeight: Int, left: Int, top: Int
    private var board: LifeBoard
    private var ages: [Int]
    /// Zero when a new pattern is due.
    private var generation = 0
    private var lastGlider = 0.0

    init(_ scene: Scene, _ dice: Dice) {
        (self.scene, self.dice) = (scene, dice)
        let icon = Bitmap.critter
        var columns = min(scene.width / icon.width, 144), rows = min(scene.height / icon.height, 155)
        usesIcons = columns >= 32 && rows >= 32
        // The patterns need this much room. The cells are plain squares then.
        if !usesIcons { (columns, rows) = (32, 32) }
        (cellWidth, cellHeight) = (max(1, scene.width / columns), max(1, scene.height / rows))
        left = (scene.width - cellWidth * columns) / 2
        top = (scene.height - cellHeight * rows) / 2
        board = LifeBoard(columns: columns, rows: rows)
        ages = Array(repeating: 0, count: columns * rows)
    }

    func draw(on canvas: Canvas, now: Double) {
        var old = board
        if generation == 0 {
            canvas.clear()
            old = LifeBoard(columns: board.columns, rows: board.rows)
            board = old
            place(Self.patterns[dice.below(Self.patterns.count)])
            lastGlider = now
        } else {
            board = board.next()
            if now - lastGlider > 30 {
                addGlider()
                lastGlider = now
            }
        }
        var erased: [Box] = []
        for index in board.alive.indices {
            if board.alive[index] {
                // The colours stop before they come round to red again.
                ages[index] = old.alive[index] ? min(ages[index] + 1, scene.colors * 7 / 10) : 1
                drawCell(index, canvas)
            } else if old.alive[index] {
                erased.append(box(index))
            }
        }
        if !erased.isEmpty { canvas.boxes(erased, .black) }
        generation = generation > scene.count ? 0 : generation + 1
    }

    private func box(_ index: Int) -> Box {
        scene.box(left + index % board.columns * cellWidth, top + index / board.columns * cellHeight, cellWidth, cellHeight)
    }

    private func drawCell(_ index: Int, _ canvas: Canvas) {
        let box = box(index), ink = scene.ink(ages[index])
        if usesIcons { canvas.bitmap(.critter, at: box.origin, ink) } else { canvas.boxes([box], ink) }
    }

    private func place(_ pattern: Pattern) {
        for (row, line) in pattern.rows.enumerated() {
            for (column, mark) in line.enumerated() where mark == "#" {
                board.set(column: board.columns / 2 + pattern.x + column, row: board.rows / 2 + pattern.y + row)
            }
        }
    }

    /// A glider that flies about toward the centre.
    private func addGlider() {
        let column = 3 + dice.below(board.columns - 5), row = 3 + dice.below(board.rows - 5)
        let right = column > board.columns / 2 ? -1 : 1, down = row > board.rows / 2 ? -1 : 1
        for (x, y) in [(2, 0), (2, 1), (2, 2), (1, 2), (0, 1)] { board.set(column: column + x * right, row: row + y * down) }
    }

    struct Pattern { var x: Int, y: Int, rows: [String] }

    /// Upper left corner relative to the centre, and the cells.
    static let patterns: [Pattern] = [
        // eight
        Pattern(x: -3, y: -3, rows: [
            "###", "###", "###", "...###", "...###", "...###",
        ]),
        // pulsar
        Pattern(x: 1, y: 1, rows: [
            "#####", "#...#",
        ]),
        // barber
        Pattern(x: -7, y: -7, rows: [
            "##", "#.#", "", "..#.#", "", "....#.#", "", "......#.#", "", "........#.#", "", "..........#.#",
            "...........##",
        ]),
        // hertz
        Pattern(x: -7, y: -6, rows: [
            ".....##", ".....##", "", "##...####...##", "#.#.#....#.#.#", "..#.##...#.#", "#.#.#....#.#.#",
            "##...####...##", "", ".....##", ".....##",
        ]),
        // tumbler
        Pattern(x: -7, y: -6, rows: [
            ".##..........##", ".##..........##", "", "", "", "", "", "", "", "", "", "..#..........#",
            "#.#..........#.#", "#.#..........#.#", "##............##",
        ]),
        // period4
        Pattern(x: -8, y: -8, rows: [
            "...##", ".#.#", "#.....#", ".#...##", "", "...#.#", "....#",
        ]),
        // period5
        Pattern(x: -8, y: -8, rows: [
            "...##", "..#..#", ".#....#", "#......#", "#......#", ".#....#", "..#..#", "...##",
        ]),
        // period6
        Pattern(x: -8, y: -8, rows: [
            "....##", "##.#", "##..#..#", ".....#.#", "......#", "", ".....##", ".....##",
        ]),
        // pinwheel
        Pattern(x: -8, y: -8, rows: [
            "....##", "....##", "", "....####", "...#.#..#.##", "...#...##.##", "##.#..#.#", "##.#....#", "....####",
            "", "......##", "......##",
        ]),
        // bracket
        Pattern(x: -1, y: -1, rows: [
            "###", ".##", "###",
        ]),
        // cc
        Pattern(x: -3, y: -1, rows: [
            "###.###", "##..##", "###.###",
        ]),
        // dolby
        Pattern(x: -3, y: -1, rows: [
            "###.###", "##...##", "###.###",
        ]),
        // horizon
        Pattern(x: -15, y: 0, rows: [
            "##############################",
        ]),
        // shear
        Pattern(x: -10, y: -2, rows: [
            "...##########", ".....##########", ".......##########", "##########", "##########",
        ]),
        // vertigo
        Pattern(x: 0, y: -7, rows: [
            "#", "#", "#", "#", "#", "#", "#", "#", "#", "#", "#", "#", "#", "#", "#",
        ]),
        // crossbar
        Pattern(x: -5, y: 0, rows: [
            "##########",
        ]),
        // goalposts
        Pattern(x: -8, y: -7, rows: [
            "#...............#", "#...............#", "#...............#", "#...............#", "#...............#",
            "#...............#", "#...............#", "#...............#", "#...............#", "#...............#",
            "#...............#", "#...............#", "#...............#", "#...............#", "#...............#",
        ]),
        // diagonal
        Pattern(x: -8, y: -8, rows: [
            "##", ".##", "..##", "...##", "....##", ".....##", "......##", ".......##", "........##", ".........##",
            "..........##", "...........##", "............##", ".............##", "..............##",
            "...............##",
        ]),
        // labyrinth
        Pattern(x: -4, y: -4, rows: [
            "#########", "#...#...#", "#.#####.#", "#.#...#.#", "#.#####.#", "#.#...#.#", "#.#####.#", "#...#...#",
            "#########",
        ]),
    ]
}
