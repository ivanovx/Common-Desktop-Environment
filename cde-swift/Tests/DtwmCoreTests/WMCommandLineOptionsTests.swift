import DtwmCore
import XCTest

final class WMCommandLineOptionsTests: XCTestCase {
    func testStandardXtOptionsPopulateResourcesAndRuntimeFlags() throws {
        let options = try WMCommandLineOptions.parse([
            "-display", ":1", "-name", "myMwm", "-xrm", "myMwm*showFeedback: none",
            "-bg", "#112233", "-foreground", "white", "-bd", "black", "-bw", "3",
            "-fn", "fixed", "-geometry", "1200x700+0+0", "-iconic", "-rv",
            "-synchronous", "-xnllanguage", "C.UTF-8", "-selectionTimeout", "45000",
        ], applicationIdentity: "mwm")

        XCTAssertEqual(options.displayName, ":1")
        XCTAssertEqual(options.instanceName, "myMwm")
        XCTAssertEqual(options.language, "C.UTF-8")
        XCTAssertTrue(options.synchronous)
        var db = ResourceDatabase(options.commandLineResources.joined(separator: "\n"))
        XCTAssertEqual(db.value(names: ["myMwm", "background"], classes: ["Mwm", "Background"]), "#112233")
        XCTAssertEqual(db.value(names: ["myMwm", "foreground"], classes: ["Mwm", "Foreground"]), "white")
        XCTAssertEqual(db.value(names: ["myMwm", "borderColor"], classes: ["Mwm", "BorderColor"]), "black")
        XCTAssertEqual(db.value(names: ["myMwm", "borderWidth"], classes: ["Mwm", "BorderWidth"]), "3")
        XCTAssertEqual(db.value(names: ["myMwm", "font"], classes: ["Mwm", "Font"]), "fixed")
        XCTAssertEqual(db.value(names: ["myMwm", "geometry"], classes: ["Mwm", "Geometry"]), "1200x700+0+0")
        XCTAssertEqual(db.value(names: ["myMwm", "iconic"], classes: ["Mwm", "Iconic"]), "true")
        XCTAssertEqual(db.value(names: ["myMwm", "reverseVideo"], classes: ["Mwm", "ReverseVideo"]), "on")
        XCTAssertEqual(db.value(names: ["myMwm", "selectionTimeout"], classes: ["Mwm", "SelectionTimeout"]), "45000")
        XCTAssertEqual(db.value(names: ["myMwm", "showFeedback"], classes: ["Mwm", "ShowFeedback"]), "none")

        let order = options.commandLineResources
        XCTAssertTrue(order.contains("myMwm*synchronous: on"))
        XCTAssertTrue(order.contains("myMwm.xnllanguage: C.UTF-8"))
        db.merge(ResourceDatabase("myMwm*showFeedback: system\n"))
        db.merge(ResourceDatabase("myMwm*showFeedback: command-line\n"))
        XCTAssertEqual(db.value(names: ["myMwm", "showFeedback"], classes: ["Mwm", "ShowFeedback"]), "command-line")
    }

    func testAliasesAndUniqueXtAbbreviations() throws {
        let options = try WMCommandLineOptions.parse([
            "-dis", ":4", "-sel", "300", "-xn", "en_US.UTF-8", "-fg", "white", "+rv", "+synchronous",
        ], applicationIdentity: "dtwm")
        XCTAssertEqual(options.displayName, ":4")
        XCTAssertEqual(options.language, "en_US.UTF-8")
        XCTAssertFalse(options.synchronous)
        let db = ResourceDatabase(options.commandLineResources.joined(separator: "\n"))
        XCTAssertEqual(db.value(names: ["dtwm", "selectionTimeout"], classes: ["Dtwm", "SelectionTimeout"]), "300")
        XCTAssertEqual(db.value(names: ["dtwm", "reverseVideo"], classes: ["Dtwm", "ReverseVideo"]), "off")
        XCTAssertEqual(db.value(names: ["dtwm", "foreground"], classes: ["Dtwm", "Foreground"]), "white")
    }

    func testMissingAndAmbiguousOptionsProduceStableErrors() {
        XCTAssertThrowsError(try WMCommandLineOptions.parse(["-geometry"], applicationIdentity: "mwm")) {
            XCTAssertEqual(String(describing: $0), "-geometry requires a value")
        }
        // Xt leaves ambiguous/unknown options in argv and legacy ProcessCommandLine
        // ignores everything except its two screen switches.
        XCTAssertNoThrow(try WMCommandLineOptions.parse(["-b", "red", "-unknown"], applicationIdentity: "mwm"))
        XCTAssertThrowsError(try WMCommandLineOptions.parse(["-selectionTimeout"], applicationIdentity: "mwm")) {
            XCTAssertEqual(String(describing: $0), "-selectionTimeout requires a value")
        }
    }

    func testHelpAndVersionAreRecognizedBeforeDisplayStartup() throws {
        XCTAssertTrue(try WMCommandLineOptions.parse(["-help"], applicationIdentity: "mwm").showHelp)
        XCTAssertTrue(try WMCommandLineOptions.parse(["-version"], applicationIdentity: "mwm").showVersion)
    }

    func testLegacyMwmFilesRemainUsableAsParityFixtures() throws {
        let motifRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let mwmDirectory = motifRoot.appendingPathComponent("clients/mwm")
        let fixtures = motifRoot.appendingPathComponent("Tests/DtwmCoreTests/Fixtures")
        // The C Motif tree (clients/mwm) is no longer part of the project.
        try XCTSkipUnless(FileManager.default.fileExists(atPath: mwmDirectory.appendingPathComponent("system.mwmrc").path),
                          "legacy clients/mwm sources are not present")
        let systemMenu = try String(contentsOf: mwmDirectory.appendingPathComponent("system.mwmrc"), encoding: .utf8)
        let appDefaults = try String(contentsOf: mwmDirectory.appendingPathComponent("Mwm.ad"), encoding: .utf8)
        let userMenu = try String(contentsOf: fixtures.appendingPathComponent(".mwmrc"), encoding: .utf8)
        let resourceManager = try String(contentsOf: fixtures.appendingPathComponent("RESOURCE_MANAGER"), encoding: .utf8)

        let parsedMenu = try MwmConfiguration.parse(systemMenu)
        XCTAssertFalse(parsedMenu.menus.isEmpty)
        XCTAssertFalse(parsedMenu.keyBindings.isEmpty)
        let defaultWindowMenu = try XCTUnwrap(parsedMenu.menus["DefaultWindowMenu"])
        XCTAssertEqual(defaultWindowMenu.items.map(\.label), ["Restore", "Move", "Size", "Minimize", "Maximize", "Lower", "", "Close"])
        XCTAssertEqual(defaultWindowMenu.items.first?.action, .restore)
        XCTAssertEqual(defaultWindowMenu.items[4].action, .maximize)
        XCTAssertEqual(defaultWindowMenu.items.last?.action, .kill)
        let userConfiguration = try MwmConfiguration.parse(userMenu)
        XCTAssertEqual(userConfiguration.menus["DefaultWindowMenu"]?.items.last?.label, "Close")
        XCTAssertEqual(userConfiguration.menus["LocalWindowActions"]?.items.first?.action, .kill)

        let resources = ResourceDatabase(appDefaults + "\n" + resourceManager)
        XCTAssertFalse(resources.isEmpty)
        func resource(_ key: String, _ className: String) -> String? {
            resources.value(names: ["mwm", key], classes: ["Mwm", className])
        }
        XCTAssertEqual(resource("keyboardFocusPolicy", "KeyboardFocusPolicy"), "explicit")
        XCTAssertEqual(resource("showFeedback", "ShowFeedback"), "behavior move resize")
        XCTAssertEqual(resource("frameBorderWidth", "FrameBorderWidth"), "2")
        var typedResources = MwmResources()
        typedResources.merge(resources, applicationIdentity: "mwm")
        XCTAssertEqual(typedResources.keyboardFocusPolicy, .explicit)
    }
}
