/// image.c: logos of the X Window System that jump around.
final class Logos: Saver {
    private let scene: Scene, dice: Dice
    private var cells: [(x: Int, y: Int)] = []

    init(_ scene: Scene, _ dice: Dice) { (self.scene, self.dice) = (scene, dice) }

    func draw(on canvas: Canvas, now: Double) {
        let logo = Bitmap.xLogo
        let columns = scene.width / logo.width, rows = scene.height / logo.height
        let isSmall = columns < 2 || rows < 2
        let left = (scene.width - logo.width * (isSmall ? 1 : columns)) / 2
        let top = (scene.height - logo.height * (isSmall ? 1 : rows)) / 2
        func corner(_ cell: (x: Int, y: Int)) -> Point { Point(left + cell.x * logo.width, top + cell.y * logo.height) }
        if cells.isEmpty { canvas.clear() }
        if !isSmall, !cells.isEmpty { canvas.boxes(cells.map { Box(corner($0), logo.width, logo.height) }, .black) }
        cells = (0..<(isSmall ? 1 : min(scene.count, 256))).map { _ in isSmall ? (0, 0) : (dice.below(columns), dice.below(rows)) }
        for cell in cells { canvas.bitmap(logo, at: corner(cell), scene.ink(dice.below(scene.colors))) }
    }
}
