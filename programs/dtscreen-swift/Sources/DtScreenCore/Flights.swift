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

/// pyro.c: fireworks.
final class Pyro: Saver {
    private struct Star { var x = 0.0, y = 0.0, speedX: Double, speedY: Double }
    private struct Rocket {
        var x: Double, y: Double, speedX: Double, speedY: Double
        var fuse: Int, starCount: Int
        var ink: Ink, secondInk: Ink
        var isDouble: Bool
        var stars: [Star] = []
        var hasBurst = false
        /// What is on the screen of it.
        var drawn: [Box] = []
    }

    private let scene: Scene, dice: Dice
    private let usualOdds: Int, starSize: Int, gravity: Double
    private var odds: Int, fusillade = 0
    private var rockets: [Rocket] = []
    private var isFirst = true

    init(_ scene: Scene, _ dice: Dice) {
        (self.scene, self.dice) = (scene, dice)
        usualOdds = max(1, 5000 / scene.count)
        odds = usualOdds
        starSize = scene.height <= 64 ? 1 : 2
        gravity = Double(scene.height) * 0.0002
    }

    func draw(on canvas: Canvas, now: Double) {
        if isFirst { canvas.clear() }
        // The first one comes right away.
        if isFirst || dice.once(in: odds) {
            isFirst = false
            if dice.once(in: 250) { (odds, fusillade) = (max(1, usualOdds / 10), dice.between(90, 110)) }
            ignite()
            if fusillade > 0 {
                fusillade -= 1
                if fusillade == 0 { odds = usualOdds }
            }
        }
        for index in rockets.indices {
            if !rockets[index].drawn.isEmpty { canvas.boxes(rockets[index].drawn, .black) }
            rockets[index].drawn = []
            if !rockets[index].hasBurst { rise(&rockets[index], canvas) }
            if rockets[index].hasBurst { shine(&rockets[index], canvas) }
        }
        rockets.removeAll { $0.hasBurst && $0.fuse < 0 }
    }

    private func ignite() {
        let width = Double(scene.width), height = Double(scene.height)
        let x = Double(dice.below(scene.width)), fastest = width * 0.0025
        var speedX = dice.real(-fastest, fastest)
        // So that fewer rockets leave the screen.
        if (x < width / 16 && speedX < 0) || (x > width - width / 16 && speedX > 0) { speedX = -speedX }
        let speedY = -dice.real(height * 0.016, height * 0.018)
        let fuse = dice.between(50, 100), stars = dice.between(50, 75), color = dice.below(scene.colors)
        let isDouble = dice.once(in: 10)
        let count = !isDouble && dice.once(in: 75) ? dice.between(5, 15) : 1
        for number in 0..<count where rockets.count < scene.count {
            rockets.append(Rocket(
                x: x + dice.real(Double(number) * 7.6, Double(number) * 8.4), y: height - 1, speedX: speedX,
                speedY: speedY * dice.real(0.97, 1.03), fuse: dice.between(fuse * 90 / 100, fuse * 110 / 100), starCount: stars,
                ink: scene.ink(color), secondInk: scene.ink(color + scene.colors / 2), isDouble: isDouble))
        }
    }

    private func rise(_ rocket: inout Rocket, _ canvas: Canvas) {
        rocket.fuse -= 1
        guard rocket.fuse >= 0 else {
            rocket.hasBurst = true
            rocket.fuse = dice.between(50, 100)
            rocket.stars = (0..<rocket.starCount).map { _ in
                let speed = dice.real(0, Double(scene.height) * 0.0016), angle = dice.real(0, 2 * .pi)
                return Star(speedX: speed * cos(angle), speedY: speed * sin(angle))
            }
            return
        }
        rocket.x += rocket.speedX
        rocket.y += rocket.speedY
        rocket.speedY += gravity
        rocket.drawn = [scene.box(pixel(rocket.x), pixel(rocket.y), 2, 4 + dice.below(4))]
        canvas.boxes(rocket.drawn, scene.ink(3)) // Just the right shade of orange.
    }

    private func shine(_ rocket: inout Rocket, _ canvas: Canvas) {
        rocket.fuse -= 1
        guard rocket.fuse >= 0 else { return }
        // The stars go out one after the other.
        if rocket.fuse <= 7 { rocket.stars.removeLast(rocket.stars.count - rocket.stars.count * 90 / 100) }
        let fall = gravity * 0.2
        for index in rocket.stars.indices {
            rocket.stars[index].x += rocket.stars[index].speedX
            rocket.stars[index].y += rocket.stars[index].speedY
            rocket.stars[index].speedY += fall
        }
        let center = (x: rocket.x, y: rocket.y), stars = rocket.stars
        func cloud(_ scale: Double) -> [Box] {
            stars.map { scene.box(pixel(center.x + scale * $0.x), pixel(center.y + scale * $0.y), starSize, starSize) }
        }
        let inner = cloud(1), outer = rocket.isDouble ? cloud(1.7) : []
        rocket.x += rocket.speedX
        rocket.y += rocket.speedY
        rocket.speedY += fall
        canvas.boxes(inner, rocket.ink)
        if !outer.isEmpty { canvas.boxes(outer, rocket.secondInk) }
        rocket.drawn = inner + outer
    }
}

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
