import EDSGeometry
import MotifGraphics
import XCTest

final class PaintedSceneTests: XCTestCase {
    private typealias Part = ScenePart<Character>
    private let window = PixelRect(x: 0, y: 0, width: 100, height: 20)

    /// Cells of 10 pixels, with a gap between them, over a background.
    private func row(_ looks: String) -> [Part] {
        [Part(window, ".")] + looks.enumerated().map { Part(cell($0.offset), $0.element) }
    }

    private func cell(_ index: Int) -> PixelRect { PixelRect(x: index * 12, y: 2, width: 10, height: 10) }

    func testFirstUpdatePaintsEverythingAndTheSameSceneNothing() {
        var scene = PaintedScene<Character>()
        XCTAssertEqual(scene.update(to: row("abc"), in: window), [window])
        XCTAssertEqual(scene.update(to: row("abc"), in: window), [])
        scene.invalidate()
        XCTAssertEqual(scene.update(to: row("abc"), in: window), [window])
    }

    func testOnlyChangedPartsAreDamaged() {
        var scene = PaintedScene<Character>()
        _ = scene.update(to: row("abcd"), in: window)
        XCTAssertEqual(scene.update(to: row("aXcd"), in: window), [cell(1)])
        XCTAssertEqual(Set(scene.update(to: row("YXcZ"), in: window)), [cell(0), cell(3)])
        XCTAssertEqual(scene.update(to: row("YXc"), in: window), [cell(3)])
    }

    func testMovedPartDamagesBothPlaces() {
        var scene = PaintedScene<Character>()
        _ = scene.update(to: [Part(window, "."), Part(cell(0), "a")], in: window)
        XCTAssertEqual(Set(scene.update(to: [Part(window, "."), Part(cell(4), "a")], in: window)), [cell(0), cell(4)])
    }

    func testChangedOrderIsDamage() {
        var scene = PaintedScene<Character>()
        let below = PixelRect(x: 0, y: 0, width: 10, height: 10), above = PixelRect(x: 5, y: 0, width: 10, height: 10)
        _ = scene.update(to: [Part(window, "."), Part(below, "a"), Part(above, "b")], in: window)
        XCTAssertEqual(scene.update(to: [Part(window, "."), Part(above, "b"), Part(below, "a")], in: window),
                       [below.union(above)])
    }

    func testRepeatedPartIsDamageWhenOneGoes() {
        // Two translucent parts in one place are darker than one.
        var scene = PaintedScene<Character>()
        _ = scene.update(to: [Part(window, "."), Part(cell(1), "a"), Part(cell(1), "a"), Part(cell(3), "b")], in: window)
        XCTAssertEqual(scene.update(to: [Part(window, "."), Part(cell(1), "a"), Part(cell(3), "b")], in: window), [cell(1)])
    }

    func testDamageStaysInsideTheWindow() {
        var scene = PaintedScene<Character>()
        _ = scene.update(to: [Part(window, ".")], in: window)
        let half = PixelRect(x: 95, y: 0, width: 10, height: 10)
        XCTAssertEqual(scene.update(to: [Part(window, "."), Part(half, "a")], in: window),
                       [PixelRect(x: 95, y: 0, width: 5, height: 10)])
        scene.invalidate(PixelRect(x: 200, y: 0, width: 5, height: 5))
        XCTAssertEqual(scene.update(to: scene.parts, in: window), [])
    }

    func testPartsInDamageComeFromBackToFront() {
        var scene = PaintedScene<Character>()
        _ = scene.update(to: row("abcd"), in: window)
        var painted: [Character] = [], areas: [[PixelRect]] = []
        scene.forEachPart(in: [cell(3), cell(1)]) { painted.append($0.look); areas.append($1) }
        XCTAssertEqual(painted, [".", "b", "d"])
        XCTAssertEqual(areas, [[cell(3), cell(1)], [cell(1)], [cell(3)]])
    }

    /// Painting only the damage must end in the same pixels as painting
    /// everything, whatever the change.
    func testPartialPaintingMatchesFullPainting() {
        var random = SystemRandomNumberGenerator()
        let size = PixelRect(x: 0, y: 0, width: 40, height: 30)
        func paint(_ scene: PaintedScene<Character>, in damage: [PixelRect], on pixels: inout [UInt32]) {
            scene.forEachPart(in: damage) { part, areas in
                for y in 0..<size.height {
                    for x in 0..<size.width where areas.contains(where: { $0.contains(x: x, y: y) }) {
                        // Depends on what is below, like a translucent part.
                        let below = part.look == "." ? 0 : pixels[y * size.width + x]
                        pixels[y * size.width + x] = below &* 31 &+ part.look.unicodeScalars.first!.value
                    }
                }
            }
        }
        for _ in 0..<40 {
            var scene = PaintedScene<Character>(limit: Int.random(in: 1...6, using: &random))
            var partial = [UInt32](repeating: 0, count: size.width * size.height)
            var parts: [Part] = []
            for _ in 0..<12 {
                for _ in 0..<Int.random(in: 0...3, using: &random) {
                    let part = Part(PixelRect(x: Int.random(in: 0..<38, using: &random), y: Int.random(in: 0..<28, using: &random),
                                              width: Int.random(in: 1...12, using: &random), height: Int.random(in: 1...9, using: &random)),
                                    "abc".randomElement(using: &random)!)
                    parts.insert(part, at: Int.random(in: 0...parts.count, using: &random))
                    if Bool.random(using: &random) { parts.remove(at: Int.random(in: 0..<parts.count, using: &random)) }
                    if parts.count > 1, Bool.random(using: &random) { parts.swapAt(0, parts.count - 1) }
                    if Bool.random(using: &random) { parts.append(part) }
                }
                let all = [Part(size, ".")] + parts
                let damage = scene.update(to: all, in: size)
                paint(scene, in: damage, on: &partial)
                var full = [UInt32](repeating: 0, count: partial.count)
                paint(scene, in: [size], on: &full)
                XCTAssertEqual(partial, full)
            }
        }
    }

    private func list(_ rows: [Character], from top: Int, in area: PixelRect, height: Int = 4) -> [Part] {
        [Part(PixelRect(x: 0, y: 0, width: 40, height: 30), ".")] + rows.enumerated().compactMap { index, look in
            let frame = PixelRect(x: area.x, y: area.y + index * height - top, width: area.width, height: height)
            return frame.intersects(area) ? Part(frame, look, visible: frame.intersection(area)) : nil
        }
    }

    func testScrollingPaintsOnlyTheNewStrip() {
        var scene = PaintedScene<Character>()
        let bounds = PixelRect(x: 0, y: 0, width: 40, height: 30), area = PixelRect(x: 5, y: 5, width: 30, height: 20)
        let rows = Array("abcdefghijklmnop"), thumb = Character("T")
        func parts(_ top: Int) -> [Part] {
            list(rows, from: top, in: area) + [Part(PixelRect(x: 35, y: 5 + top / 4, width: 5, height: 5), thumb)]
        }
        _ = scene.update(to: parts(0), in: bounds)
        let damage = scene.update(to: parts(8), in: bounds, moving: SceneShift(area, by: -8), isUniform: { $0 == "." })
        XCTAssertEqual(damage.shift, SceneShift(area, by: -8))
        XCTAssertEqual(damage.rects, [PixelRect(x: 5, y: 17, width: 30, height: 8), PixelRect(x: 35, y: 5, width: 5, height: 7)])
        XCTAssertEqual(damage.presented, [area, PixelRect(x: 35, y: 5, width: 5, height: 7)])
        XCTAssertTrue(scene.update(to: parts(8), in: bounds, moving: SceneShift(area, by: 0), isUniform: { $0 == "." }).isEmpty)
    }

    /// Moving the pixels and painting the rest must end in the same pixels
    /// as painting everything, also when the hint is wrong.
    func testScrolledPaintingMatchesFullPainting() {
        var random = SystemRandomNumberGenerator()
        let size = PixelRect(x: 0, y: 0, width: 40, height: 30), area = PixelRect(x: 4, y: 5, width: 28, height: 19)
        func paint(_ scene: PaintedScene<Character>, in damage: [PixelRect], on pixels: inout [UInt32]) {
            scene.forEachPart(in: damage) { part, areas in
                for y in 0..<size.height {
                    for x in 0..<size.width where areas.contains(where: { $0.contains(x: x, y: y) }) {
                        // Depends on the place in the frame and on what is below.
                        let below = part.look == "." ? 0 : pixels[y * size.width + x]
                        let place = part.look == "." ? 0 : (y - part.frame.y) * 100 + x - part.frame.x
                        pixels[y * size.width + x] = below &* 31 &+ part.look.unicodeScalars.first!.value &+ UInt32(truncatingIfNeeded: place)
                    }
                }
            }
        }
        for _ in 0..<60 {
            var scene = PaintedScene<Character>(limit: Int.random(in: 1...6, using: &random))
            var partial = [UInt32](repeating: 0, count: size.width * size.height)
            var rows = Array("abcdefghijklmnopqrst"), top = 0, extra: [Part] = []
            for _ in 0..<12 {
                let old = top
                top = max(0, top + Int.random(in: -12...12, using: &random))
                if Bool.random(using: &random) { rows[Int.random(in: 0..<rows.count, using: &random)] = "X" }
                if Bool.random(using: &random) {
                    extra = [Part(PixelRect(x: Int.random(in: 0..<35, using: &random), y: Int.random(in: 0..<28, using: &random),
                                            width: Int.random(in: 1...20, using: &random), height: Int.random(in: 1...15, using: &random)), "Z")]
                }
                if Int.random(in: 0..<4, using: &random) == 0 {
                    let lost = PixelRect(x: 2, y: Int.random(in: 0..<25, using: &random), width: 9, height: 4)
                    for y in lost.y..<lost.maxY { for x in lost.x..<lost.maxX { partial[y * size.width + x] = 7 } }
                    scene.invalidate(lost)
                }
                let isWrong = Int.random(in: 0..<5, using: &random) == 0
                let shift = SceneShift(area, by: isWrong ? Int.random(in: -25...25, using: &random) : old - top)
                let damage = scene.update(to: list(rows, from: top, in: area) + extra, in: size, moving: shift, isUniform: { $0 == "." })
                let before = partial
                if let shift = damage.shift {
                    for y in area.y..<area.maxY where (area.y..<area.maxY).contains(y - shift.dy) {
                        for x in area.x..<area.maxX { partial[y * size.width + x] = before[(y - shift.dy) * size.width + x] }
                    }
                }
                paint(scene, in: damage.rects, on: &partial)
                var full = [UInt32](repeating: 0, count: partial.count)
                paint(scene, in: [size], on: &full)
                XCTAssertEqual(partial, full)
                for y in 0..<size.height {
                    for x in 0..<size.width where partial[y * size.width + x] != before[y * size.width + x] {
                        XCTAssertTrue(damage.presented.contains { $0.contains(x: x, y: y) })
                    }
                }
            }
        }
    }
}
