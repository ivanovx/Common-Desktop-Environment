/// swarm.c: bees that follow a wasp.
final class Swarm: Saver {
    private struct Flier {
        var x: Int, y: Int, speedX = 0, speedY = 0
        var old: Segment?
    }
    private let scene: Scene, dice: Dice
    /// The wasp stays this far from the edges.
    private let borderX: Int, borderY: Int
    private var wasp: Flier
    private var bees: [Flier]
    private var color = 0

    init(_ scene: Scene, _ dice: Dice) {
        (self.scene, self.dice) = (scene, dice)
        // Less in a preview, which would be all border.
        borderX = min(50, scene.width / 4)
        borderY = min(50, scene.height / 4)
        wasp = Flier(x: borderX + dice.below(scene.width - 2 * borderX), y: borderY + dice.below(scene.height - 2 * borderY))
        bees = (0..<scene.count).map { _ in
            Flier(x: dice.below(scene.width), y: dice.below(scene.height), speedX: dice.around(7), speedY: dice.around(7))
        }
    }

    private func limited(_ value: Int, _ limit: Int) -> Int { min(max(value, -limit), limit) }

    func draw(on canvas: Canvas, now: Double) {
        if color == 0 { canvas.clear() }
        let target = (x: wasp.x, y: wasp.y)
        wasp.speedX = limited(wasp.speedX + dice.around(5), 12)
        wasp.speedY = limited(wasp.speedY + dice.around(5), 12)
        wasp.x += wasp.speedX
        wasp.y += wasp.speedY
        if wasp.x < borderX || wasp.x > scene.width - borderX - 1 {
            wasp.speedX = -wasp.speedX
            wasp.x += wasp.speedX
        }
        if wasp.y < borderY || wasp.y > scene.height - borderY - 1 {
            wasp.speedY = -wasp.speedY
            wasp.y += wasp.speedY
        }
        let waspLine = Segment(Point(wasp.x, wasp.y), Point(target.x, target.y)), oldWaspLine = wasp.old
        wasp.old = waspLine

        // Don't let things settle down.
        bees[dice.below(bees.count)].speedX += dice.around(3)
        bees[dice.below(bees.count)].speedY += dice.around(3)

        var erased = oldWaspLine.map { [$0] } ?? [], drawn: [Segment] = []
        for index in bees.indices {
            var bee = bees[index]
            let start = Point(bee.x, bee.y), dx = target.x - bee.x, dy = target.y - bee.y
            let distance = max(1, abs(dx) + abs(dy))
            bee.speedX = limited(bee.speedX + dx * 3 / distance, 11)
            bee.speedY = limited(bee.speedY + dy * 3 / distance, 11)
            bee.x += bee.speedX
            bee.y += bee.speedY
            if let old = bee.old { erased.append(old) }
            let line = Segment(Point(bee.x, bee.y), start)
            bee.old = line
            drawn.append(line)
            bees[index] = bee
        }
        if !erased.isEmpty { canvas.segments(erased, .black) }
        canvas.segments([waspLine], .white)
        canvas.segments(drawn, scene.ink(color))
        color += 1
    }
}
