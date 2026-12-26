@testable import DtPanelCore
import Foundation
import XCTest

final class SVGCacheTests: XCTestCase {
    private var directory = ""
    private var cache: SVGCache { SVGCache(directory: directory + "/cache") }
    private var svg: String { directory + "/a.svg" }
    private let picture = (0..<64).map { UInt32($0) }

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "svgcache-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try "<svg/>".write(toFile: svg, atomically: true, encoding: .utf8)
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: directory) }

    private func read(_ width: Int32 = 8, _ height: Int32 = 8) -> [UInt32]? {
        var pixels = [UInt32](repeating: 0, count: Int(width * height))
        return cache.read(svg, width, height, into: &pixels) ? pixels : nil
    }

    func testKeepsThePicture() {
        XCTAssertNil(read())
        cache.write(svg, 8, 8, picture)
        XCTAssertEqual(read(), picture)
        XCTAssertNil(read(4, 16))   // another size
    }

    func testAChangedFileIsDrawnAgain() throws {
        cache.write(svg, 8, 8, picture)
        try "<svg></svg>".write(toFile: svg, atomically: true, encoding: .utf8)
        XCTAssertNil(read())
    }

    func testADamagedFileIsNotUsed() throws {
        cache.write(svg, 8, 8, picture)
        let name = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: directory + "/cache").first)
        XCTAssertEqual(truncate(directory + "/cache/" + name, 100), 0)
        XCTAssertNil(read())
    }

    func testDrawsFromTheCacheAndLeavesNoTemporaryFiles() throws {
        cache.write(svg, 8, 8, picture)
        var pixels = [UInt32](repeating: 0, count: 64)
        XCTAssertEqual(cachedSVG(svg, 8, 8, &pixels, 64, cache: cache), 1)
        XCTAssertEqual(pixels, picture)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory + "/cache").count, 1)
    }
}
