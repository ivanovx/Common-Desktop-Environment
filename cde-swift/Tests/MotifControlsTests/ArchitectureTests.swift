import CDEWork
import CDEGeometry
import MotifTheme
import XCTest
@testable import MotifControls
@testable import MotifGraphics
@testable import MotifX11

final class WidgetTreeTests: XCTestCase {
    private func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> PixelRect { PixelRect(x: x, y: y, width: w, height: h) }

    func testPaintOrderIsDepthFirst() {
        var tree = WidgetTree()
        let box = tree.add(frame: rect(0, 0, 100, 100))
        let inner = tree.add(frame: rect(10, 10, 20, 20), parent: box)
        let other = tree.add(frame: rect(200, 0, 10, 10))
        let deep = tree.add(frame: rect(12, 12, 5, 5), parent: inner)
        let second = tree.add(frame: rect(40, 40, 20, 20), parent: box)
        XCTAssertEqual(tree.paintOrder(), [box, inner, deep, second, other])
    }

    func testHitTestPrefersTopmostAndSkipsHiddenAndDisabled() {
        var tree = WidgetTree()
        let box = tree.add(frame: rect(0, 0, 100, 100))
        let button = tree.add(frame: rect(10, 10, 20, 20), parent: box)
        XCTAssertEqual(tree.hitTest(x: 15, y: 15), button)
        XCTAssertEqual(tree.hitTest(x: 50, y: 50), box)
        XCTAssertNil(tree.hitTest(x: 150, y: 50))
        tree.setHidden(button, true)
        XCTAssertEqual(tree.hitTest(x: 15, y: 15), box)
        tree.setHidden(button, false)
        tree.setEnabled(box, false)
        XCTAssertNil(tree.hitTest(x: 15, y: 15), "a disabled box disables what is inside")
        XCTAssertFalse(tree.isInteractive(button))
    }

    func testRemoveDropsSubtreeAndReusesSlots() {
        var tree = WidgetTree()
        let first = tree.add(frame: rect(0, 0, 1, 1))
        let box = tree.add(frame: rect(0, 0, 50, 50))
        let child = tree.add(frame: rect(1, 1, 2, 2), parent: box)
        let last = tree.add(frame: rect(0, 0, 1, 1))
        XCTAssertEqual(Set(tree.remove(box)), [box, child])
        XCTAssertEqual(tree.paintOrder(), [first, last])
        XCTAssertEqual(tree.count, 2)
        let reused = tree.add(frame: rect(5, 5, 5, 5))
        XCTAssertTrue(reused == box || reused == child)
        XCTAssertEqual(tree.paintOrder(), [first, last, reused])
    }

    func testPaintOrderClippedToDamage() {
        var tree = WidgetTree()
        let left = tree.add(frame: rect(0, 0, 10, 10))
        _ = tree.add(frame: rect(100, 100, 10, 10))
        XCTAssertEqual(tree.paintOrder(intersecting: rect(5, 5, 2, 2)), [left])
    }
}

final class DamageRegionTests: XCTestCase {
    func testOverlappingAndTouchingRectsMerge() {
        var damage = DamageRegion()
        damage.add(PixelRect(x: 0, y: 0, width: 10, height: 10))
        damage.add(PixelRect(x: 10, y: 0, width: 10, height: 10))
        XCTAssertEqual(damage.rects, [PixelRect(x: 0, y: 0, width: 20, height: 10)])
        damage.add(PixelRect(x: 100, y: 100, width: 5, height: 5))
        XCTAssertEqual(damage.rects.count, 2)
        // Bridges both: everything becomes one box.
        damage.add(PixelRect(x: 15, y: 5, width: 90, height: 96))
        XCTAssertEqual(damage.rects, [PixelRect(x: 0, y: 0, width: 105, height: 105)])
    }

    func testLimitMergesIntoBounds() {
        var damage = DamageRegion(limit: 2)
        for index in 0..<3 { damage.add(PixelRect(x: index * 50, y: 0, width: 5, height: 5)) }
        XCTAssertEqual(damage.rects, [PixelRect(x: 0, y: 0, width: 105, height: 5)])
    }
}

final class ThemeCacheTests: XCTestCase {
    func testBevelColorsFrameTheBackground() {
        for hex: UInt32 in [0x101010, 0xAEB2C3, 0xF0F0F0] {
            let colors = BevelColors(background: RGBColor(hex: hex))
            func luma(_ c: RGBColor) -> Double { 0.25 * c.red + 0.625 * c.green + 0.125 * c.blue }
            XCTAssertGreaterThan(luma(colors.topShadow), luma(colors.bottomShadow), String(hex, radix: 16))
            XCTAssertNotEqual(colors.select, colors.background)
        }
    }

    func testCacheReturnsSharedPatterns() {
        let cache = ThemeCache()
        let stops = [GradientStop(0, 0x000000), GradientStop(1, 0xFFFFFF)]
        let first = cache.verticalGradient(top: 0, bottom: 20, stops: stops)
        XCTAssertNotNil(first)
        XCTAssertEqual(first, cache.verticalGradient(top: 0, bottom: 20, stops: stops))
        XCTAssertNotNil(cache.stipple)
        XCTAssertEqual(cache.stipple, cache.stipple)
        XCTAssertEqual(cache.bevel(for: RGBColor(hex: 0x808080)), BevelColors(background: RGBColor(hex: 0x808080)))
    }
}

final class TimerSchedulerTests: XCTestCase {
    func testDueTimersFireInDeadlineOrderAndRepeat() {
        let scheduler = TimerScheduler()
        var fired: [String] = []
        scheduler.schedule("late", after: 0.002) { fired.append("late") }
        scheduler.schedule("early", after: 0.001) { fired.append("early") }
        scheduler.schedule("tick", after: 0.001, repeating: true) { fired.append("tick") }
        scheduler.schedule("never", after: 60) { fired.append("never") }
        let now = MonotonicClock.now() + 10_000_000
        scheduler.fireDue(now: now)
        XCTAssertEqual(Set(fired), ["early", "late", "tick"])
        XCTAssertLessThan(fired.firstIndex(of: "early")!, fired.firstIndex(of: "late")!)
        XCTAssertTrue(scheduler.isScheduled("tick"))
        XCTAssertFalse(scheduler.isScheduled("early"))
        XCTAssertGreaterThan(scheduler.pollTimeout(now: now), 0)
    }

    func testPollTimeoutWithoutTimersWaitsForever() {
        XCTAssertEqual(TimerScheduler().pollTimeout(), -1)
    }
}

final class RepaintQueueTests: XCTestCase {
    private final class Probe: Repaintable {
        var count = 0
        func repaintNow() { count += 1 }
    }

    func testWaitsForTheEndOfTheBatchWhileALoopRuns() {
        let probe = Probe()
        RepaintQueue.add(probe)
        XCTAssertEqual(probe.count, 1, "no loop: at once")
        RepaintQueue.begin()
        RepaintQueue.add(probe)
        XCTAssertEqual(probe.count, 1)
        RepaintQueue.end()
        XCTAssertEqual(probe.count, 2)
    }
}

final class RasterSurfaceTests: XCTestCase {
    func testThinStripsTakeLittleMemoryAndKeepTheirBuffer() {
        let raster = RasterSurface()
        XCTAssertTrue(raster.prepare(width: 800, height: 4))
        XCTAssertLessThanOrEqual(raster.bufferWidth * raster.bufferHeight, 896 * 8)
        let buffer = raster.surface
        XCTAssertTrue(raster.prepare(width: 810, height: 5))
        XCTAssertEqual(raster.surface, buffer, "a small change must not allocate")
        XCTAssertTrue(raster.prepare(width: 40, height: 4))
        XCTAssertLessThan(raster.bufferWidth, 896, "a much smaller strip gives the memory back")
    }
}

final class FormKeyTests: XCTestCase {
    func testKeypadAndCursorKeys() {
        XCTAssertEqual(FormKey(keysym: 0xff96, isControl: false, isAlt: false, isShift: false).symbol, .left)
        XCTAssertEqual(FormKey(keysym: 0xffff, isControl: false, isAlt: false, isShift: false).symbol, .delete)
        XCTAssertEqual(FormKey(keysym: 0x61, isControl: true, isAlt: false, isShift: false).command, "a")
    }
}
