import Foundation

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
