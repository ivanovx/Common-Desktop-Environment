import CCairo
import Foundation
@testable import MotifDesktop
import MotifTheme
import XCTest

final class WallpaperCacheTests: XCTestCase {
    private var directory = ""
    private var picture: String { directory + "/red.png" }
    private var cache: String { directory + "/cache" }

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "wallpaper-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try save(red: 1, green: 0)
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: directory) }

    private func save(red: Double, green: Double) throws {
        let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 10, 10)
        let context = cairo_create(surface)
        cairo_set_source_rgb(context, red, green, 0)
        cairo_paint(context)
        cairo_destroy(context)
        XCTAssertEqual(cairo_surface_write_to_png(surface, picture), CAIRO_STATUS_SUCCESS)
        cairo_surface_destroy(surface)
    }

    private func pixel(size: Int = 64) throws -> UInt32 {
        let surface = try XCTUnwrap(WallpaperCache.wallpaper(picture, mode: .stretch, color: RGBColor(hex: 0), width: size,
                                                             height: size, directory: cache))
        defer { cairo_surface_destroy(surface) }
        XCTAssertEqual(cairo_image_surface_get_format(surface), CAIRO_FORMAT_RGB24, "comes from the file")
        WallpaperCache.unload(surface)   // and is read again
        let data = try XCTUnwrap(cairo_image_surface_get_data(surface))
        let middle = size / 2 * Int(cairo_image_surface_get_stride(surface)) + size / 2 * 4
        return UnsafeRawPointer(data + middle).load(as: UInt32.self) & 0xFF_FFFF
    }

    func testTheSamePictureFromTheFile() throws {
        XCTAssertEqual(try pixel(), 0xFF0000)
        XCTAssertEqual(try pixel(), 0xFF0000)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache).count, 1)
    }

    func testAChangedPictureIsDrawnAgain() throws {
        XCTAssertEqual(try pixel(), 0xFF0000)
        usleep(20_000)
        try save(red: 0, green: 1)
        XCTAssertEqual(try pixel(), 0x00FF00)
    }

    func testKeepsOnlyAFewFiles() throws {
        for size in 60..<70 { _ = try pixel(size: size) }
        XCTAssertLessThanOrEqual(try FileManager.default.contentsOfDirectory(atPath: cache).count, 4)
    }

    func testAPlainColourHasNoPicture() {
        XCTAssertNil(WallpaperCache.wallpaper(nil, mode: .fill, color: RGBColor(hex: 0), width: 8, height: 8, directory: cache))
    }
}
