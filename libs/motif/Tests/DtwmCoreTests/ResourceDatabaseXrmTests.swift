import CX11
import DtwmCore
import XCTest

/// What Xlib's own resource manager finds for a name and class, the
/// reference the Swift ResourceDatabase is checked against.
func xrmLookup(_ database: String, name: String, className: String) -> String? {
    XrmInitialize()
    guard let db = XrmGetStringDatabase(database) else { return nil }
    defer { XrmDestroyDatabase(db) }
    var type: UnsafeMutablePointer<CChar>?
    var value = XrmValue(size: 0, addr: nil)
    guard XrmGetResource(db, name, className, &type, &value) != 0, let addr = value.addr else { return nil }
    return String(decoding: UnsafeRawBufferPointer(start: addr, count: Int(value.size)).prefix { $0 != 0 }, as: UTF8.self)
}

final class ResourceDatabaseXrmTests: XCTestCase {
    func testWorkspaceListSetsCountUnlessWorkspaceCountIsExplicit() {
        var fromList = MwmResources()
        fromList.merge("Mwm*workspaceList: Main Mail Tools")
        XCTAssertEqual(fromList.workspaceList, ["Main", "Mail", "Tools"])
        XCTAssertFalse(fromList.workspaceCountSpecified)
        XCTAssertEqual(fromList.effectiveWorkspaceCount, 3)

        var explicitCount = MwmResources()
        explicitCount.merge("Mwm*workspaceCount: 2\nMwm*workspaceList: Main Mail Tools")
        XCTAssertEqual(explicitCount.workspaceCount, 2)
        XCTAssertTrue(explicitCount.workspaceCountSpecified)
        XCTAssertEqual(explicitCount.effectiveWorkspaceCount, 2)
    }

    func testShowFeedbackPolicyUsesCStyleBitmaskTokens() {
        var resources = MwmResources()
        resources.merge(
            ResourceDatabase("mwm*showFeedback: behavior -move +resize\n"),
            applicationIdentity: "mwm"
        )
        XCTAssertEqual(resources.showFeedbackOptions, [.behavior, .resize])

        resources.merge(ResourceDatabase("mwm*showFeedback: -move\n"), applicationIdentity: "mwm")
        XCTAssertEqual(resources.showFeedbackOptions, [.behavior, .resize, .placement, .restart, .quit, .kill])
    }

    func testIconPlacementMatchesLegacyPrimarySecondaryAndTightRules() {
        var resources = MwmResources()
        resources.merge(
            ResourceDatabase("mwm*iconPlacement: top right tight\nmwm*iconPlacementMargin: -1\n"),
            applicationIdentity: "mwm"
        )
        XCTAssertEqual(resources.iconPlacement, "top right tight")
        XCTAssertEqual(resources.iconPlacementMargin, -1)

        resources.merge(ResourceDatabase("mwm*iconPlacement: left right bottom nonsense\n"), applicationIdentity: "mwm")
        XCTAssertEqual(resources.iconPlacement, "left bottom")
        XCTAssertTrue(resources.diagnostics.contains { $0.contains("iconplacement") && $0.contains("nonsense") })
    }

    func testMalformedResourceLinesAreDiagnosedAndInvalidValuesKeepDefaults() {
        let database = ResourceDatabase(
            "broken resource line\n: empty-name\nmwm..showFeedback: malformed-name\nmwm*showFeedback: maybe\nmwm*saveUnder: maybe\n",
            source: "-xrm"
        )
        var resources = MwmResources()
        resources.merge(database, applicationIdentity: "mwm")
        XCTAssertTrue(resources.showFeedback, "an invalid boolean must keep the C-compatible default")
        XCTAssertFalse(resources.saveUnder)
        XCTAssertTrue(resources.diagnostics.contains { $0.contains("-xrm:1") && $0.contains("missing ':'") })
        XCTAssertTrue(resources.diagnostics.contains { $0.contains("-xrm:2") && $0.contains("empty resource name") })
        XCTAssertTrue(resources.diagnostics.contains { $0.contains("-xrm:3") && $0.contains("invalid resource name") })
        XCTAssertTrue(resources.diagnostics.contains { $0.contains("showfeedback") && $0.contains("unknown feedback tokens") })
        XCTAssertTrue(resources.diagnostics.contains { $0.contains("saveunder") && $0.contains("invalid value 'maybe'") })
    }

    func testLookupMatchesXrmForBindingsWildcardsAndSkippedLevels() {
        let cases: [(String, [String], [String])] = [
            ("mwm.foo: tight\nmwm*foo: loose\n", ["mwm", "foo"], ["Mwm", "Foo"]),
            ("mwm*client.foo: skipped\nmwm.client.foo: tight\n", ["mwm", "client", "foo"], ["Mwm", "Client", "Foo"]),
            ("*.foo: wildcard\nMwm*foo: class\nmwm*foo: name\n", ["mwm", "foo"], ["Mwm", "Foo"]),
            ("mwm*?*foo: question\nmwm*client*foo: named\n", ["mwm", "client", "foo"], ["Mwm", "Client", "Foo"]),
            ("mwm*client.foo: class-tight\nmwm*client*foo: name-loose\n", ["mwm", "client", "foo"], ["Mwm", "Client", "Foo"]),
            ("mwm.foo: first\nmwm.foo: last\n", ["mwm", "foo"], ["Mwm", "Foo"]),
        ]

        for (text, names, classes) in cases {
            let swiftValue = ResourceDatabase(text).value(names: names, classes: classes)
            let name = names.joined(separator: ".")
            let className = classes.joined(separator: ".")
            let xrmValue = xrmLookup(text, name: name, className: className)
            XCTAssertEqual(swiftValue, xrmValue, "Xrm mismatch for database:\n\(text)")
        }
    }

    func testNameAndClassPrecedenceAcrossLooseAndTightBindingsMatchesXrm() {
        let databases = [
            "*foreground: wildcard\nMwm*foreground: class\nmwm*foreground: name\n",
            "mwm.client.foreground: tight-name\nMwm*Client*foreground: loose-class\n",
            "mwm*foreground: one\nMwm.foreground: two\n",
            "mwm*client*foreground: deep-name\nMwm*foreground: shallow-class\n",
        ]
        for database in databases {
            let names = ["mwm", "client", "foreground"]
            let classes = ["Mwm", "Client", "Foreground"]
            let swiftValue = ResourceDatabase(database).value(names: names, classes: classes)
            XCTAssertEqual(swiftValue, xrmLookup(database, name: "mwm.client.foreground",
                                                 className: "Mwm.Client.Foreground"), "\(database)")
        }
    }
}

final class MwmResourceSourceLoaderTests: XCTestCase {
    func testAppDefaultsPathExpandsCustomizationAndUsesNameClassIdentity() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let appDefaults = root.appendingPathComponent("blue/Mwm")
        try FileManager.default.createDirectory(
            at: appDefaults.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try "wmAlias*autoRaiseDelay: 123\n".write(to: appDefaults, atomically: true, encoding: .utf8)

        let database = MwmResourceSourceLoader.load(
            applicationIdentity: "mwm",
            applicationName: "wmAlias",
            serverDatabase: "wmAlias*customization: blue\n",
            environment: ["XFILESEARCHPATH": root.appendingPathComponent("%C/%N").path,
                         "XUSERFILESEARCHPATH": root.appendingPathComponent("missing/%N").path],
            homeDirectory: root.appendingPathComponent("home"),
            hostName: "test-host"
        )
        XCTAssertEqual(
            ResourceDatabase(database).value(
                names: ["wmAlias", "autoRaiseDelay"],
                classes: ["Mwm", "AutoRaiseDelay"]
            ),
            "123"
        )
    }

    func testSourcePriorityMatchesXtStyleMergeOrderAndSearchPathSubstitution() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let systemPath = root.appendingPathComponent("system/de_DE.UTF-8/app-defaults/Mwm")
        let userPath = root.appendingPathComponent("user/Mwm")
        let appPath = root.appendingPathComponent("app/Mwm")
        let xdefaults = root.appendingPathComponent("home/.Xdefaults")
        let environmentFile = root.appendingPathComponent("environment")
        for file in [systemPath, userPath, appPath, xdefaults, environmentFile] {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
        }
        try "mwm*showFeedback: system\n".write(to: systemPath, atomically: true, encoding: .utf8)
        try "mwm*showFeedback: user-search\n".write(to: userPath, atomically: true, encoding: .utf8)
        try "mwm*showFeedback: app-directory\n".write(to: appPath, atomically: true, encoding: .utf8)
        try "mwm*showFeedback: xdefaults\n".write(to: xdefaults, atomically: true, encoding: .utf8)
        try "mwm*showFeedback: xenvironment\n".write(to: environmentFile, atomically: true, encoding: .utf8)

        let database = MwmResourceSourceLoader.load(
            applicationIdentity: "mwm",
            serverDatabase: "mwm*showFeedback: RESOURCE_MANAGER\n",
            environment: [
                "LANG": "de_DE.UTF-8",
                "XFILESEARCHPATH": root.appendingPathComponent("system/%L/app-defaults/%N").path,
                "XUSERFILESEARCHPATH": root.appendingPathComponent("user/%N").path,
                "XAPPLRESDIR": root.appendingPathComponent("app").path,
                "XENVIRONMENT": environmentFile.path,
            ],
            homeDirectory: root.appendingPathComponent("home"),
            hostName: "test-host"
        )
        XCTAssertEqual(
            ResourceDatabase(database).value(names: ["mwm", "showFeedback"], classes: ["Mwm", "ShowFeedback"]),
            "xenvironment"
        )
    }

    func testXtSearchPathsUseFirstReadableFileAndMergeScreenServerAndUserLayers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [
            "system-first/Mwm", "system-second/Mwm",
            "app/Mwm/de_DE.UTF-8", "home/Mwm",
            "home/.Xdefaults-host", "xenvironment",
        ].map { root.appendingPathComponent($0) }
        for file in files {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
        }
        try "mwm*autoRaiseDelay: 111\nmwm*showFeedback: app-default\n".write(
            to: files[0], atomically: true, encoding: .utf8
        )
        try "mwm*autoRaiseDelay: 222\n".write(to: files[1], atomically: true, encoding: .utf8)
        try "mwm*doubleClickTime: 321\nmwm*rootMenu: app-user\n".write(
            to: files[2], atomically: true, encoding: .utf8
        )
        try "mwm*doubleClickTime: 654\nmwm*rootMenu: home-user\n".write(
            to: files[3], atomically: true, encoding: .utf8
        )
        try "mwm*windowMenu: host-env\n".write(to: files[4], atomically: true, encoding: .utf8)
        try "mwm*windowMenu: process-env\nmwm*showFeedback: environment\n".write(
            to: files[5], atomically: true, encoding: .utf8
        )

        let database = MwmResourceSourceLoader.load(
            applicationIdentity: "mwm",
            serverDatabase: "mwm*rootMenu: server\nmwm*keyboardFocusPolicy: explicit\n",
            screenDatabase: "mwm*rootMenu: screen\nmwm*keyboardFocusPolicy: pointer\n",
            environment: [
                "LANG": "de_DE.UTF-8",
                "XFILESEARCHPATH": root.appendingPathComponent("system-first/%N").path
                    + ":" + root.appendingPathComponent("system-second/%N").path,
                "XAPPLRESDIR": root.appendingPathComponent("app").path,
                "XENVIRONMENT": files[5].path,
            ],
            homeDirectory: root.appendingPathComponent("home"),
            hostName: "host"
        )
        let resources = ResourceDatabase(database)
        func value(_ key: String) -> String? {
            resources.value(names: ["mwm", key], classes: ["Mwm", key.prefix(1).uppercased() + key.dropFirst()])
        }
        XCTAssertEqual(value("autoRaiseDelay"), "111", "only the first readable app-default file is merged")
        XCTAssertEqual(value("doubleClickTime"), "321", "XAPPLRESDIR locale path precedes the home fallback")
        XCTAssertEqual(value("rootMenu"), "server", "RESOURCE_MANAGER overrides screen and user resources")
        XCTAssertEqual(value("keyboardFocusPolicy"), "explicit", "server resource overrides screen resource")
        XCTAssertEqual(value("windowMenu"), "process-env", "XENVIRONMENT overrides the server and app-defaults")
        XCTAssertEqual(value("showFeedback"), "environment")
    }

    func testXdefaultsFallbackAndHostSpecificEnvironmentDatabase() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try "mwm*showFeedback: .Xdefaults\n".write(
            to: home.appendingPathComponent(".Xdefaults"), atomically: true, encoding: .utf8
        )
        try "mwm*showFeedback: host-specific\n".write(
            to: home.appendingPathComponent(".Xdefaults-test-host"), atomically: true, encoding: .utf8
        )
        let database = MwmResourceSourceLoader.load(
            applicationIdentity: "mwm", serverDatabase: "", environment: [:],
            homeDirectory: home, hostName: "test-host"
        )
        XCTAssertEqual(
            ResourceDatabase(database).value(names: ["mwm", "showFeedback"], classes: ["Mwm", "ShowFeedback"]),
            "host-specific"
        )
    }
}
