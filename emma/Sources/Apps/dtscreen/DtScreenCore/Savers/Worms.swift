import Foundation

/// worm.c: worms that wriggle about, and leave at one edge to come in at
/// the other.
final class Worms: Saver {
    private static let size = 2, directions = 36
    private struct Worm { var body: [Point?], tail = 0, x: Int, y: Int, direction: Int }
    private let scene: Scene, dice: Dice
    private var worms: [Worm]
    private var shift = 0

    init(_ scene: Scene, _ dice: Dice) {
        (self.scene, self.dice) = (scene, dice)
        worms = (0..<min(scene.count, 64)).map { _ in
            Worm(body: Array(repeating: nil, count: scene.width < 100 ? 5 : 50), x: scene.width / 2, y: scene.height / 2,
                 direction: dice.below(Self.directions))
        }
    }

    func draw(on canvas: Canvas, now: Double) {
        if shift == 0 { canvas.clear() }
        var erased: [Box] = [], drawn: [Int: [Box]] = [:]
        func wrapped(_ value: Int, _ limit: Int) -> Int { ((value % limit) + limit) % limit }
        for index in worms.indices {
            var worm = worms[index]
            worm.tail = (worm.tail + 1) % worm.body.count
            if let old = worm.body[worm.tail] { erased.append(Box(old, Self.size, Self.size)) }
            worm.direction = (worm.direction + (dice.once(in: 2) ? 1 : Self.directions - 1)) % Self.directions
            let angle = Double(worm.direction) * 2 * .pi / Double(Self.directions)
            worm.x = wrapped(worm.x + Int((2 * cos(angle)).rounded()), scene.width)
            worm.y = wrapped(worm.y + Int((2 * sin(angle)).rounded()), scene.height)
            worm.body[worm.tail] = Point(worm.x, worm.y)
            drawn[scene.colors > 0 ? (index + shift) % scene.colors : 0, default: []]
                .append(Box(Point(worm.x, worm.y), Self.size, Self.size))
            worms[index] = worm
        }
        if !erased.isEmpty { canvas.boxes(erased, .black) }
        for (color, boxes) in drawn { canvas.boxes(boxes, scene.ink(color)) }
        shift += 1
    }
}
