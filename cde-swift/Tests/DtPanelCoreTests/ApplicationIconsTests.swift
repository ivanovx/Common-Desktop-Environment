import Foundation
import XCTest
@testable import DtPanelCore

final class ApplicationIconsTests: XCTestCase {
    func testApplications() {
        XCTAssertEqual(IconNames.candidates(for: "libreoffice-writer"), ["x-office-document", "libreoffice-writer"])
        XCTAssertEqual(IconNames.candidates(for: "libreoffice24.2-calc").first, "x-office-spreadsheet")
        XCTAssertEqual(IconNames.candidates(for: "org.libreoffice.LibreOffice.impress").first, "x-office-presentation")
        XCTAssertEqual(IconNames.candidates(for: "libreoffice-startcenter").first, "applications-office")
        XCTAssertEqual(IconNames.candidates(for: "org.gnome.Nautilus").first, "system-file-manager")
        // Its own mark first.
        XCTAssertEqual(IconNames.candidates(for: "firefox-esr"), ["firefox-esr", "applications-internet"])
        XCTAssertEqual(IconNames.candidates(for: "unknown"), ["unknown"])
    }

    func testOwnIconIsNotTheOneOfItsKind() throws {
        let root = NSTemporaryDirectory() + "own-\(UUID().uuidString)", files = FileManager.default
        defer { try? files.removeItem(atPath: root) }
        try files.createDirectory(atPath: root + "/categories", withIntermediateDirectories: true)
        files.createFile(atPath: root + "/categories/applications-graphics.svg", contents: Data())
        let locator = IconLocator(directories: [root])
        XCTAssertNil(locator.ownPath(for: "darktable-not-installed"))
        XCTAssertNil(locator.ownPath(for: "darktable"))
        XCTAssertNotNil(locator.path(for: "darktable", resolution: .medium))
    }

    /// Every name the desktop maps to is drawn in assets/icons.
    func testMappedIconsExist() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let icons = root.appendingPathComponent("assets/icons").path
        guard let walk = FileManager.default.enumerator(atPath: icons) else { throw XCTSkip("no assets") }
        var names = Set<String>()
        for case let file as String in walk where file.hasSuffix(".svg") { names.insert(String((file as NSString).lastPathComponent.dropLast(4))) }
        try XCTSkipIf(names.count < 100, "no assets")
        for name in Set(ApplicationIcons.kinds.values).union(ApplicationIcons.marks.values) { XCTAssertTrue(names.contains(name), name) }
        for (name, mapped) in IconNames.freedesktop { XCTAssertTrue(mapped.contains(where: names.contains), name) }
    }

    func testNetworkManager() {
        let status = NetworkManagerWireless(output: "no:40:WPA2:Home\nyes:72:WPA2:Home\n:55::Cafe\\: free\nno:90:WPA1:\n")
        XCTAssertEqual(status.network, "Home")
        XCTAssertEqual(status.networks, [WirelessNetwork(name: "Home", signal: 72, isSecured: true),
                                         WirelessNetwork(name: "Cafe: free", signal: 55, isSecured: false)])
    }
}
