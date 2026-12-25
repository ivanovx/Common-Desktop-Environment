@testable import DtScreenCore
import XCTest

/// SplitMix64: the same numbers on every run.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}

/// Counts what is drawn, and remembers what shall be erased.
private final class Recorder: Canvas {
    var clears = 0, colored = 0
    var inks: [Ink] = []
    var segments: [Segment] = []
    private func note(_ ink: Ink, _ count: Int) {
        XCTAssertGreaterThan(count, 0)
        inks.append(ink)
        if ink != .black { colored += count }
    }
    func clear() { clears += 1; segments = [] }
    func points(_ points: [Point], _ ink: Ink) { note(ink, points.count) }
    func segments(_ list: [Segment], _ ink: Ink) {
        note(ink, list.count)
        if ink != .black { segments += list; return }
        for old in list {
            guard let index = segments.firstIndex(of: old) else { XCTFail("erases a line that is not there"); continue }
            segments.remove(at: index)
        }
    }
    func boxes(_ boxes: [Box], _ ink: Ink) { note(ink, boxes.count) }
    func bitmap(_ bitmap: Bitmap, at point: Point, _ ink: Ink) {
        XCTAssertEqual(bitmap.bits.count, (bitmap.width + 7) / 8 * bitmap.height)
        note(ink, 1)
    }
}

final class SaverTests: XCTestCase {
    /// Previews in the Style Manager are small; some of the C savers divide
    /// by zero or write past their arrays in such windows.
    func testEverySaverInWindowsOfEverySize() {
        for mode in SaverMode.allCases {
            for (width, height) in [(1, 1), (40, 30), (99, 64), (100, 100), (131, 131), (1920, 1080)] {
                for (colors, count) in [(64, mode.settings.count), (0, mode.settings.count), (3, 1), (64, 500)] {
                    let canvas = Recorder(), dice = Dice(Seeded(state: UInt64(width * 31 + count)))
                    let saver = mode.saver(Scene(width: width, height: height, colors: colors, count: count), dice)
                    for step in 0..<40 { saver.draw(on: canvas, now: Double(step)) }
                    XCTAssertGreaterThanOrEqual(canvas.clears, 1, "\(mode)")
                    if mode != .blank, mode != .flame, mode != .random { XCTAssertGreaterThan(canvas.colored, 0, "\(mode)") }
                    if colors == 0 {
                        XCTAssertFalse(canvas.inks.contains { if case .color = $0 { true } else { false } }, "\(mode)")
                    }
                }
            }
        }
    }

    func testLineTrailsHaveAnEnd() {
        for (mode, limit) in [(SaverMode.qix, 64), (.rotor, 100), (.swarm, 101)] {
            let canvas = Recorder()
            let saver = mode.saver(Scene(width: 800, height: 600, colors: 64, count: mode.settings.count), Dice(Seeded(state: 7)))
            for step in 0..<300 { saver.draw(on: canvas, now: Double(step) / 100) }
            XCTAssertEqual(canvas.segments.count, limit, "\(mode)")
        }
    }

    func testLifeRules() {
        var board = LifeBoard(columns: 5, rows: 5)
        for column in 1...3 { board.set(column: column, row: 2) }
        let upright = board.next()
        XCTAssertEqual(upright.alive.indices.filter { upright.alive[$0] }, [7, 12, 17])
        XCTAssertEqual(upright.next().alive, board.alive)
    }

    func testGliderCrossesTheEdge() {
        var board = LifeBoard(columns: 8, rows: 8)
        for (x, y) in [(1, 0), (2, 1), (0, 2), (1, 2), (2, 2)] { board.set(column: x, row: y) }
        let start = board.alive
        for _ in 0..<32 { board = board.next() }
        XCTAssertEqual(board.alive, start)
    }

    func testPatternsFitTheSmallestBoard() {
        XCTAssertEqual(Life.patterns.count, 19)
        for pattern in Life.patterns {
            XCTAssertGreaterThanOrEqual(16 + pattern.x, 0)
            XCTAssertLessThanOrEqual(16 + pattern.x + (pattern.rows.map(\.count).max() ?? 0), 32)
            XCTAssertTrue(pattern.rows.joined().contains("#"))
        }
    }

    func testModes() {
        XCTAssertEqual(SaverMode(prefix: "li"), .life)
        XCTAssertEqual(SaverMode(prefix: "Pyro"), .pyro)
        XCTAssertNil(SaverMode(prefix: ""))
        XCTAssertNil(SaverMode(prefix: "lifeless"))
        for seed in 0..<50 {
            XCTAssertFalse([.random, .blank].contains(SaverMode.random.chosen(Dice(Seeded(state: UInt64(seed))))))
        }
    }

    func testOptionsAndResources() throws {
        let resources = ["mode": "life", "life.delay": " 2000", "delay": "5", "batchcount": "12", "mono": "on"]
        func lookup(_ path: [String]) -> String? { resources[path.joined(separator: ".")] }
        let plain = try ScreenOptions([]).run(Dice(), resource: lookup)
        XCTAssertEqual(plain.mode, .life)
        XCTAssertEqual(plain.settings, .init(delay: 2000, count: 12, saturation: 1))
        XCTAssertTrue(plain.isMono)
        XCTAssertFalse(plain.creates)
        let given = try ScreenOptions(["-mode", "rotor", "+mono", "-create", "-delay", "0", "-nice", "99"]).run(Dice(), resource: lookup)
        XCTAssertEqual(given, .init(mode: .rotor, settings: .init(delay: 1000, count: 12, saturation: 0.4), isMono: false,
                                    creates: true, nice: 19))
        XCTAssertThrowsError(try ScreenOptions(["-mode", "x"]).run(Dice()) { _ in nil })
        for bad in [["-delay"], ["-delay", "x"], ["-foo"]] { XCTAssertThrowsError(try ScreenOptions(bad)) }
        XCTAssertEqual(try ScreenOptions(["-help"]).request, .help)
    }

    func testSaverInfo() {
        XCTAssertEqual(SaverInfo("3 2 1a00007 400001")?.windows, [0x1a00007, 0x400001])
        XCTAssertEqual(SaverInfo("3 1 1a00007")?.serial, 3)
        for bad in ["", "3", "3 1", "3 2 1", "x 1 1", "1 0 1", "1 1 zz"] { XCTAssertNil(SaverInfo(bad), bad) }
    }

    func testColorRamp() {
        let ramp = colorRamp(count: 6, saturation: 1)
        XCTAssertEqual(ramp.map { [$0.red, $0.green, $0.blue] },
                       [[255, 0, 0], [255, 255, 0], [0, 255, 0], [0, 255, 255], [0, 0, 255], [255, 0, 255]])
        XCTAssertEqual(colorRamp(count: 64, saturation: 0).map(\.red).min(), 255)
    }
}
