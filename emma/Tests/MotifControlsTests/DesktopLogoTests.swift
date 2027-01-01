import EDSImages
import DtPanelCore
import Foundation
import MotifDesktop
import MotifGraphics
import XCTest

final class DesktopLogoTests: XCTestCase {
    private let logos = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../assets/logos").standardized.path

    func testPathCommands() throws {
        let path = try XCTUnwrap(VectorPath(data: "M1 2H4V6L-1-2Q2 1 5 -2Z"))
        XCTAssertEqual(path.elements, [
            .move(.init(1, 2)), .line(.init(4, 2)), .line(.init(4, 6)), .line(.init(-1, -2)),
            .curve(.init(1, 0), .init(3, 0), .init(5, -2)), .close,
        ])
        XCTAssertEqual(path.bounds?.least, .init(-1, -2))
        XCTAssertEqual(path.bounds?.greatest, .init(5, 6))
        for broken in ["M1", "m1 2", "M1 2A3 4", "1 2", "M1 2Z3"] { XCTAssertNil(VectorPath(data: broken), broken) }
    }

    func testTheShippedLogosAreRead() throws {
        let emblem = try XCTUnwrap(DesktopLogo.emblem.load(from: ["/nowhere", logos]))
        XCTAssertEqual(emblem.paths.count, 1)
        XCTAssertEqual(emblem.aspectRatio, 1018.06 / 410, accuracy: 0.01)
        let line = try XCTUnwrap(DesktopLogo.line.load(from: [logos]))
        XCTAssertGreaterThan(line.aspectRatio, 10)
        XCTAssertNil(VectorArtwork(svg: "<svg/>"))
    }

    func testLaunchButtonFace() {
        let path = NSTemporaryDirectory() + "launch-face-\(getpid())"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let settings = AppletSettings(path: path)
        XCTAssertEqual(LaunchButtonFace(settings), .both)
        settings.set(LaunchButtonFace.settingsKey, "icon")
        XCTAssertEqual(LaunchButtonFace(AppletSettings(path: path)), .icon)

        XCTAssertNil(DesktopLogo.launchButton(.text, directories: [logos]).logo)
        XCTAssertNil(DesktopLogo.launchButton(.icon, directories: [logos]).label)
        XCTAssertNotNil(DesktopLogo.launchButton(.both, directories: [logos]).label)
        // Without the file the button is not left empty.
        XCTAssertEqual(DesktopLogo.launchButton(.icon, directories: []).label, "Launch")
    }
}
