// The savers with a model of their own: rotor, pyro and flame.

import Foundation

/// rotor.c: a pen at the end of several arms, whose lengths and speeds
/// change slowly.
final class Rotor: Saver {
    private static let trail = 100, linesPerPicture = 50, maximumAngle = 10000.0

    /// A value on its way from one random number to the next.
    private struct Drift {
        var start = 0.0, end: Double
        var steps = 1.0, step = 1.0
        var value: Double { start + (end - start) / steps * step }
    }
    private struct Arm { var radius = Drift(end: 100), ratio = Drift(end: 10) }

    private let scene: Scene, dice: Dice
    private var arms: [Arm]
    private var lines: [Segment?] = Array(repeating: nil, count: Rotor.trail)
    private var next = 0, color = 0
    private var angle: Double, isForward = true
    private var last: (x: Int, y: Int)?

    init(_ scene: Scene, _ dice: Dice) {
        (self.scene, self.dice) = (scene, dice)
        arms = Array(repeating: Arm(), count: scene.count > 12 ? 3 : scene.count)
        angle = Double(dice.below(Int(Self.maximumAngle)) / 3)
    }

    /// A small window shows the same pattern, twelve times smaller.
    private func point(_ place: (x: Int, y: Int)) -> Point {
        let scale = scene.width < 100 ? 12 : 1
        return Point(scene.width / 2 + place.x / scale, scene.height / 2 + place.y / scale)
    }

    func draw(on canvas: Canvas, now: Double) {
        if last == nil { canvas.clear() }
        for _ in 0..<Self.linesPerPicture {
            var here = (x: 0, y: 0)
            for index in arms.indices {
                renew(&arms[index].radius) { Double(dice.below(40000)) / 100 - 200 }
                renew(&arms[index].ratio) { Double(dice.below(2000)) / 100 - 10 }
                let turn = angle * arms[index].ratio.value, radius = arms[index].radius.value
                here.x += Int(cos(turn) * radius)
                here.y += Int(sin(turn) * radius)
                arms[index].radius.step += 1
                arms[index].ratio.step += 1
            }
            if let last {
                if let old = lines[next] { canvas.segments([old], .black) }
                let line = Segment(point(last), point(here))
                canvas.segments([line], scene.ink(color))
                lines[next] = line
                next = (next + 1) % lines.count
                color += 1
            }
            last = here
            angle += isForward ? 0.01 : -0.1
            if angle >= Self.maximumAngle { (angle, isForward) = (Self.maximumAngle, false) }
            if angle <= 0 { (angle, isForward) = (0, true) }
        }
    }

    private func renew(_ drift: inout Drift, _ value: () -> Double) {
        guard drift.step >= drift.steps else { return }
        drift = Drift(start: drift.end, end: value(), steps: Double(10000 + dice.below(100_000)), step: 0)
    }
}
