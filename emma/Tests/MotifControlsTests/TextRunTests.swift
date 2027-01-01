import CCairo
import MotifControls
@testable import MotifGraphics
import XCTest

final class TextRunTests: XCTestCase {
    private func withContext(_ body: (OpaquePointer, RasterSurface) -> Void) {
        let raster = RasterSurface()
        XCTAssertTrue(raster.prepare(width: 300, height: 40))
        raster.draw { context in
            cairo_set_source_rgb(context, 1, 1, 1)
            cairo_paint(context)
            cairo_set_source_rgb(context, 0, 0, 0)
            CairoDrawing.font(context, size: 14)
            body(context, raster)
        }
    }

    private func pixels(_ raster: RasterSurface) -> [UInt8] {
        if let surface = raster.surface { cairo_surface_flush(surface) }
        return raster.data.map { Array(UnsafeBufferPointer(start: $0, count: raster.stride * raster.height)) } ?? []
    }

    /// The cached glyphs are the pixels Cairo's own call makes.
    func testSameAsCairo() {
        var ours: [UInt8] = [], cairos: [UInt8] = []
        for text in ["Calculator", "Настройки, ёж"] {
            withContext { context, raster in
                CairoDrawing.showText(context, text, x: 5.5, y: 20)
                ours = pixels(raster)
                XCTAssertEqual(CairoDrawing.extents(context, text).x_advance, CairoDrawing.offsets(context, text).last)
            }
            withContext { context, raster in
                cairo_move_to(context, 5.5, 20)
                cairo_show_text(context, text)
                cairos = pixels(raster)
            }
            XCTAssertEqual(ours, cairos, text)
            XCTAssertTrue(ours.contains(0), text)
        }
    }

    func testShaping() {
        XCTAssertFalse(TextShaping.isNeeded(for: "Plain, Обикновен, Ελληνικά … “x”"))
        for text in ["שלום", "مرحبا", "नमस्ते", "e\u{301}", "👍"] { XCTAssertTrue(TextShaping.isNeeded(for: text), text) }
        withContext { context, raster in
            let blank = pixels(raster)
            CairoDrawing.showText(context, "شكرا", x: 5, y: 20)
            XCTAssertNotEqual(pixels(raster), blank)
            XCTAssertGreaterThan(CairoDrawing.extents(context, "شكرا").x_advance, 0)
            XCTAssertEqual(CairoDrawing.offsets(context, "شكرا").count, 5)
        }
    }

    func testFitting() {
        withContext { context, _ in
            let width = CairoDrawing.extents(context, "Applications").x_advance
            XCTAssertEqual(CairoDrawing.fitted(context, "Applications", width: width), "Applications")
            let cut = CairoDrawing.fitted(context, "Applications", width: width - 1)
            XCTAssertTrue(cut.hasSuffix("…") && cut.count > 6, cut)
            XCTAssertLessThanOrEqual(CairoDrawing.extents(context, cut).x_advance, width - 1)
            XCTAssertEqual(CairoDrawing.fitted(context, "Applications", width: 2), "")
        }
        let lines = TextLayout.wrap("one two three four five six seven", width: 60, size: 11, lines: 3)
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[2].hasSuffix("…"))
        for line in lines { XCTAssertLessThanOrEqual(TextLayout.width(line, size: 11), 60, line) }
        XCTAssertEqual(TextLayout.wrap("short", width: 100, size: 11, lines: 3), ["short"])
        XCTAssertEqual(TextLayout.wrap("Supercalifragilistic", width: 40, size: 11, lines: 9).joined(), "Supercalifragilistic")
        XCTAssertEqual(TextLayout.wrap("", width: 40, size: 11, lines: 2), [""])
    }

    func testFromManyThreads() {
        DispatchQueue.concurrentPerform(iterations: 16) { worker in
            let raster = RasterSurface()
            guard raster.prepare(width: 200, height: 30) else { return }
            for turn in 0..<200 {
                raster.draw { context in
                    CairoDrawing.font(context, size: 10 + Double(turn % 4))
                    CairoDrawing.showText(context, "Window \((worker + turn) % 90)", x: 4, y: 20)
                    if turn % 20 == 0 { CairoDrawing.showText(context, "שלום \(turn)", x: 4, y: 20) }
                }
            }
        }
    }
}
