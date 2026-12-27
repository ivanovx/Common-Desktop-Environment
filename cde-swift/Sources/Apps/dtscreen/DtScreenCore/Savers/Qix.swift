/// qix.c: a line whose ends fly around, with the lines that it left behind.
final class Qix: Saver {
    private struct End { var position: Int, speed: Int, limit: Int }
    private let scene: Scene, dice: Dice
    private let speed: Int
    private var ends: [End]
    private var trail: [Segment?]
    private var next = 0, color = 0

    init(_ scene: Scene, _ dice: Dice) {
        (self.scene, self.dice) = (scene, dice)
        let isSmall = scene.width < 100, speed = isSmall ? 4 : 16
        self.speed = speed
        trail = Array(repeating: nil, count: max(1, isSmall ? scene.count / 4 : scene.count))
        ends = [scene.width, scene.height, scene.width, scene.height].map {
            End(position: dice.below($0), speed: dice.below(speed) + speed / 3, limit: $0)
        }
    }

    func draw(on canvas: Canvas, now: Double) {
        if color == 0 { canvas.clear() }
        for index in ends.indices {
            ends[index].position += ends[index].speed
            let new = dice.below(speed) + speed / 3
            if ends[index].position < 0 { ends[index].speed = new }
            if ends[index].position > ends[index].limit { ends[index].speed = -new }
        }
        if let old = trail[next] { canvas.segments([old], .black) }
        let line = Segment(Point(ends[0].position, ends[1].position), Point(ends[2].position, ends[3].position))
        canvas.segments([line], scene.ink(color))
        trail[next] = line
        next = (next + 1) % trail.count
        color += 1
    }
}
