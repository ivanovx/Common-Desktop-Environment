import Foundation

/// flame.c: cosmic flame fractals by Scott Draves.
final class Flame: Saver {
    private static let maximumPoints = 10000
    private struct Transform { var a, b, c, d, e, f: Double; var isSine: Bool }
    private let scene: Scene, dice: Dice
    private var level = 0, color: Int
    private var isPlain = false
    private var transforms: [Transform] = []
    private var points: [Point] = []
    private var visited = 0

    init(_ scene: Scene, _ dice: Dice) {
        (self.scene, self.dice) = (scene, dice)
        color = dice.below(scene.colors)
    }

    func draw(on canvas: Canvas, now: Double) {
        if level % scene.count == 0 {
            canvas.clear()
            isPlain.toggle()
        } else if scene.colors > 0 {
            color = (color + scene.colors - 1) % scene.colors
        }
        level += 1
        let count = 2 + level % 3, sines = isPlain ? 0 : dice.below(count) + 2
        transforms = (0..<count).map { index in
            func number() -> Double { Double(dice.below(1024)) / 512 - 1 }
            return Transform(a: number(), b: number(), c: number(), d: number(), e: number(), f: number(), isSine: index < sines)
        }
        points = []
        visited = 0
        _ = follow(0, 0, depth: 0)
        if !points.isEmpty { canvas.points(points, scene.ink(color)) }
    }

    private func follow(_ x: Double, _ y: Double, depth: Int) -> Bool {
        // Not deeper than 64: the stack has an end, and the points run out long before.
        guard depth < min(scene.count, 64) else {
            visited += 1
            if visited > Self.maximumPoints { return false }
            if x > -1, x < 1, y > -1, y < 1 {
                points.append(Point(Int(Double(scene.width / 2) * (x + 1)), Int(Double(scene.height / 2) * (y + 1))))
            }
            return true
        }
        for t in transforms {
            var nextX = t.a * x + t.b * y + t.c, nextY = t.d * x + t.e * y + t.f
            if t.isSine { (nextX, nextY) = (sin(nextX), sin(nextY)) }
            if !follow(nextX, nextY, depth: depth + 1) { return false }
        }
        return true
    }
}
