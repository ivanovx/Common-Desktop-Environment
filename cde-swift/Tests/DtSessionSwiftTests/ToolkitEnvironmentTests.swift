import XCTest
@testable import DtSessionSwift

final class ToolkitEnvironmentTests: XCTestCase {
    func testDefaultsAskToolkitsForServerSideFrames() {
        let values = ToolkitEnvironment.defaults(existing: [:], qtGtkThemeAvailable: true)
        XCTAssertEqual(values["GTK_CSD"], "0")
        XCTAssertEqual(values["MOZ_GTK_TITLEBAR_DECORATION"], "system")
        XCTAssertEqual(values["QT_QPA_PLATFORMTHEME"], "gtk3")
    }

    func testUserValuesWin() {
        let values = ToolkitEnvironment.defaults(
            existing: ["GTK_CSD": "1", "QT_QPA_PLATFORMTHEME": "qt6ct", "MOZ_GTK_TITLEBAR_DECORATION": ""],
            qtGtkThemeAvailable: true)
        XCTAssertNil(values["GTK_CSD"])
        XCTAssertNil(values["QT_QPA_PLATFORMTHEME"])
        // An empty value counts as unset.
        XCTAssertEqual(values["MOZ_GTK_TITLEBAR_DECORATION"], "system")
    }

    func testNoQtThemeWithoutThePlugin() {
        let values = ToolkitEnvironment.defaults(existing: [:], qtGtkThemeAvailable: false)
        XCTAssertNil(values["QT_QPA_PLATFORMTHEME"])
    }
}
