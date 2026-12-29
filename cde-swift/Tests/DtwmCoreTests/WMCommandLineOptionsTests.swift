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
}
