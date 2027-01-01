import EDSSystemPaths
import XCTest

final class SystemPathsTests: XCTestCase {
    /// Linux must keep the paths that it had before this module.
    func testLinux() {
        let paths = SystemPaths(packages: nil)
        XCTAssertEqual(paths.configuration, ["/etc/xdg"])
        XCTAssertEqual(paths.pixmaps, ["/usr/share/pixmaps"])
        XCTAssertEqual(paths.colorNames, ["/etc/X11/rgb.txt", "/usr/share/X11/rgb.txt", "/usr/lib/X11/rgb.txt"])
        XCTAssertEqual(paths.bitmaps, ["/usr/lib/X11/bitmaps"])
        XCTAssertEqual(paths.program("xterm"), "/usr/bin/xterm")
        XCTAssertEqual(paths.applicationDefaults,
                       "/etc/X11/%L/app-defaults/%N:/etc/X11/app-defaults/%N:/usr/share/X11/%L/app-defaults/%N:"
                       + "/usr/share/X11/app-defaults/%N:/usr/lib/X11/%L/app-defaults/%N:/usr/lib/X11/app-defaults/%N")
    }

    func testFreeBSD() {
        let paths = SystemPaths(packages: "/usr/local")
        XCTAssertEqual(paths.configuration, ["/usr/local/etc/xdg", "/etc/xdg"])
        XCTAssertEqual(paths.pixmaps.first, "/usr/local/share/pixmaps")
        XCTAssertEqual(paths.colorNames.first, "/usr/local/share/X11/rgb.txt")
        XCTAssertEqual(paths.program("xterm"), "/usr/local/bin/xterm")
        XCTAssertTrue(paths.applicationDefaults.contains("/usr/local/lib/X11/app-defaults/%N"))
        XCTAssertTrue(paths.qtPlugins.contains("/usr/local/lib/qt6/plugins"))
    }
}
