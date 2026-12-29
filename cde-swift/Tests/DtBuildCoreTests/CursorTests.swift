import CDEImages
@testable import DtBuildCore
import XCTest

final class CursorTests: XCTestCase {
    func testDescriptions() {
        XCTAssertEqual(CursorSources.frames("24 7 4 24x24/default.png\n32 12 10 32x32/wait_01.png 40\nbroken\n"), [
            .init(size: 24, x: 7, y: 4, name: "default", delay: 0), .init(size: 32, x: 12, y: 10, name: "wait_01", delay: 40),
        ])
        XCTAssertEqual(CursorSources.aliases(meson: "links = []\nlinks += [[\n 'wait',\n [\n 'watch',\n 'x'\n ]\n]]\nfoo('y')\n"),
                       ["watch": "wait", "x": "wait"])
    }

    func testFileRoundTrip() throws {
        let file = XcursorFile(images: [
            .init(nominalSize: 24, width: 2, height: 1, hotSpot: HotSpot(x: 1, y: 0), delay: 40, pixels: [0xFF00_00FF, 0]),
            .init(nominalSize: 48, width: 1, height: 1, hotSpot: HotSpot(x: 0, y: 0), pixels: [0x8000_0000]),
        ])
        XCTAssertEqual(XcursorFile(file.data), file)
        XCTAssertEqual(file.image(size: 40)?.nominalSize, 48)
        XCTAssertNil(XcursorFile(Data("no cursor".utf8)))
        XCTAssertEqual(XcursorFile(file.data.dropLast(4))?.images.count, 1)
    }
}
