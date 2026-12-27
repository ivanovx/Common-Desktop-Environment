import CCairo
import CDEGeometry
@testable import MotifGraphics
@testable import MotifX11
import XCTest

final class DisplayScaleTests: XCTestCase {
    func testTheVariableWinsOverTheResources() {
        XCTAssertEqual(DisplayScale.factor(environment: "2", resources: "Xft.dpi:\t96\n", height: 1080, millimeters: 290), 2)
        XCTAssertEqual(DisplayScale.factor(environment: "1", resources: "Xft.dpi:\t192\n", height: 2160, millimeters: 340), 1)
        XCTAssertEqual(DisplayScale.factor(environment: "nonsense", resources: "Xft.dpi: 192", height: 1080, millimeters: 290), 2)
    }

    func testFontResolutionDecides() {
        func factor(_ resources: String) -> Int {
            DisplayScale.factor(environment: nil, resources: resources, height: 2160, millimeters: 340)
        }
        XCTAssertEqual(factor("*foreground: black\nXft.dpi:\t120\nXft.antialias: 1\n"), 1)
        XCTAssertEqual(factor("*foreground: black\nXft.dpi:\t168\n"), 2)
        XCTAssertEqual(factor("Xft.dpi: 288"), 2) // no more than 2
    }

    func testSizeOfTheScreenWithoutResources() {
        // 27" 4K, a 14" laptop with 1080 lines, a server without millimeters
        XCTAssertEqual(DisplayScale.factor(environment: nil, resources: "", height: 2880, millimeters: 336), 2)
        XCTAssertEqual(DisplayScale.factor(environment: nil, resources: "", height: 1080, millimeters: 174), 1)
        XCTAssertEqual(DisplayScale.factor(environment: nil, resources: "", height: 2160, millimeters: 0), 1)
    }

    func testRasterOfTwoPixels() {
        let raster = RasterSurface(scale: 2)
        XCTAssertTrue(raster.prepare(width: 10, height: 6))
        XCTAssertEqual(raster.width, 10)
        XCTAssertGreaterThanOrEqual(raster.bufferWidth, 20)
        raster.draw { context in
            cairo_set_source_rgb(context, 0, 0, 0)
            cairo_paint(context)
        }
        raster.draw(clip: PixelRect(x: 3, y: 2, width: 1, height: 1)) { context in
            cairo_set_source_rgb(context, 1, 1, 1)
            cairo_paint(context)
        }
        func pixel(_ x: Int, _ y: Int) -> UInt32 {
            UnsafeRawPointer(raster.data!).loadUnaligned(fromByteOffset: y * raster.stride + x * 4, as: UInt32.self) & 0xFFFFFF
        }
        for (x, y) in [(6, 4), (7, 4), (6, 5), (7, 5)] { XCTAssertEqual(pixel(x, y), 0xFFFFFF) }
        for (x, y) in [(5, 4), (8, 4), (6, 3), (7, 6)] { XCTAssertEqual(pixel(x, y), 0) }
    }
}
