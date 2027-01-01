import Foundation

/// hopalong.c: the attractor of Barry Martin. A new one every 30 seconds.
final class Hop: Saver {
    private let scene: Scene, dice: Dice
    private var a = 0.0, b = 0.0, c = 0.0, i = 0.0, j = 0.0, step = 0.0
    private var color = 0
    private var started: Double?

    init(_ scene: Scene, _ dice: Dice) { (self.scene, self.dice) = (scene, dice) }

    private func start(_ now: Double) {
        let x = Double(scene.width / 2), y = Double(scene.height / 2)
        let range = (x * x + y * y).squareRoot() / Double(10 + dice.below(10))
        step = Double(Int(dice.real(0, 200)) - 100)
        a = dice.real(-range / 2, range / 2)
        b = dice.real(-range / 2, range / 2)
        c = dice.once(in: 2) ? 0 : dice.real(-range / 2, range / 2)
        (i, j, color) = (0, 0, 0)
        started = now
    }

    func draw(on canvas: Canvas, now: Double) {
        if started.map({ now - $0 > 30 }) ?? true {
            canvas.clear()
            start(now)
        }
        step += 1
        var points: [Point] = []
        points.reserveCapacity(scene.count)
        for _ in 0..<scene.count {
            let old = j, root = abs(b * (i + step) - c).squareRoot()
            j = a - i
            i = old + (i < 0 ? root : -root)
            points.append(Point(scene.width / 2 + pixel(i + j), scene.height / 2 - pixel(i - j)))
        }
        canvas.points(points, scene.ink(color))
        color += 1
    }
}
