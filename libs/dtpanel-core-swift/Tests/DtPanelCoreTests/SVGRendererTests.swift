@testable import DtPanelCore
import Foundation
import XCTest

final class SVGRendererTests: XCTestCase {
    func testRedSquareComesOutRed() throws {
        let path = NSTemporaryDirectory() + "dtpanel-svg-\(getpid()).svg"
        try """
        <svg xmlns="http://www.w3.org/2000/svg" width="8" height="8" viewBox="0 0 8 8">
        <rect x="0" y="0" width="8" height="4" fill="#ff0000"/></svg>
        """.write(toFile: path, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: path) }
        guard dlopen("librsvg-2.so.2", RTLD_NOW) != nil || dlopen("librsvg-2.dylib", RTLD_NOW) != nil else {
            throw XCTSkip("librsvg is not installed")
        }
        var pixels = [UInt32](repeating: 0, count: 64)
        let ok = pixels.withUnsafeMutableBufferPointer { dtpanel_svg_render(path, 8, 8, $0.baseAddress, $0.count) }
        XCTAssertEqual(ok, 1)
        XCTAssertEqual(pixels[0], 0xFFFF_0000, "top half is opaque red")
        XCTAssertEqual(pixels[63], 0, "bottom half stays clear")
        XCTAssertEqual(dtpanel_svg_render("/nonexistent.svg", 8, 8, &pixels, 64), 0)
    }
}
