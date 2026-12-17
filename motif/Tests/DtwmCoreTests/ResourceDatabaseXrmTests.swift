import CEXrm
import DtwmCore
import XCTest

final class ResourceDatabaseXrmTests: XCTestCase {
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
            var output = [CChar](repeating: 0, count: 512)
            let found = text.withCString { database in
                name.withCString { name in
                    className.withCString { className in
                        CDEXrmLookup(database, name, className, &output, output.count)
                    }
                }
            }
            let xrmValue = found == 0 ? nil : String(cString: output)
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
            var output = [CChar](repeating: 0, count: 512)
            let found = database.withCString { db in
                "mwm.client.foreground".withCString { name in
                    "Mwm.Client.Foreground".withCString { className in
                        CDEXrmLookup(db, name, className, &output, output.count)
                    }
                }
            }
            XCTAssertEqual(swiftValue, found == 0 ? nil : String(cString: output), "\(database)")
        }
    }
}

final class MwmResourceSourceLoaderTests: XCTestCase {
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
