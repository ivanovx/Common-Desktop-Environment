// The small savers of dtscreen: blank, hop, qix, image, swarm and worm.

import Foundation

/// blank.c
final class Blank: Saver {
    private var isDrawn = false
    func draw(on canvas: Canvas, now: Double) {
        if !isDrawn { canvas.clear() }
        isDrawn = true
    }
}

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
