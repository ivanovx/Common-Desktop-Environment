import EDSGeometry
import EDSImages
import XCTest
@testable import DtPanelCore

final class DesktopApplicationTests: XCTestCase {
    func testParsesDesktopExecFieldCodesWithoutShellExpansion() throws {
        let application = try XCTUnwrap(DesktopApplicationParser.parse("""
        [Desktop Entry]
        Type=Application
        Name=Text Editor
        Exec=editor --title "%c" %F %i %k %%
        Icon=editor-icon
        Categories=Utility;Development;
        """, id: "text-editor.desktop", filePath: "/apps/text-editor.desktop"))

        XCTAssertEqual(application.command, [
            "editor", "--title", "Text Editor", "--icon", "editor-icon", "/apps/text-editor.desktop", "%",
        ])
        XCTAssertEqual(application.categories, ["Utility", "Development"])
    }

    func testCatalogGroupsApplicationsAndHonorsHiddenOverrides() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dtpanel-app-catalog-\(UUID().uuidString)", isDirectory: true)
        let user = root.appendingPathComponent("user", isDirectory: true)
        let system = root.appendingPathComponent("system", isDirectory: true)
        let userApps = user.appendingPathComponent("applications", isDirectory: true)
        let systemApps = system.appendingPathComponent("applications", isDirectory: true)
        try FileManager.default.createDirectory(at: userApps, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: systemApps, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try """
        [Desktop Entry]
        Type=Application
        Name=Hidden App
        Exec=hidden-app
        Hidden=true
        """.write(to: userApps.appendingPathComponent("hidden.desktop"), atomically: true, encoding: .utf8)
        try """
        [Desktop Entry]
        Type=Application
        Name=Shadowed App
        Exec=shadowed-app
        Categories=Graphics;
        """.write(to: systemApps.appendingPathComponent("hidden.desktop"), atomically: true, encoding: .utf8)
        try """
        [Desktop Entry]
        Type=Application
        Name=Editor
        Exec=editor
        Categories=Utility;Development;
        """.write(to: systemApps.appendingPathComponent("editor.desktop"), atomically: true, encoding: .utf8)
        try """
        [Desktop Entry]
        Type=Application
        Name=Player
        Exec=player
        Categories=AudioVideo;
        """.write(to: systemApps.appendingPathComponent("player.desktop"), atomically: true, encoding: .utf8)

        var diagnostics: [String] = []
        let groups = DesktopApplicationCatalog(dataDirectories: [user, system])
            .load(diagnostics: &diagnostics)

        XCTAssertTrue(diagnostics.isEmpty)
        XCTAssertEqual(groups.map(\.category), [.accessories, .multimedia])
        XCTAssertEqual(groups.flatMap(\.applications).map(\.name), ["Editor", "Player"])
    }
}

final class XGeometryTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(XGeometry.parse("=800x600+10+20"),
                       XGeometry(flags: [.width, .height, .x, .y], x: 10, y: 20, width: 800, height: 600))
        let neg = XGeometry.parse("-0-0")
        XCTAssertEqual(neg?.flags, [.x, .y, .xNegative, .yNegative])
        XCTAssertNil(XGeometry.parse("abc"))
        XCTAssertNil(XGeometry.parse(""))
        XCTAssertNil(XGeometry.parse("10x"))
    }

    func testResolvedNegativeOffsets() {
        let g = XGeometry.parse("-10-20")!
        let r = g.resolved(screenWidth: 1000, screenHeight: 800, defaultWidth: 100, defaultHeight: 50)
        XCTAssertEqual(r.x, 890)
        XCTAssertEqual(r.y, 730)
    }
}

final class FpReaderTests: XCTestCase {
    let reader = FpReader(environment: ["HOME": "/home/ivan"])

    func testParsesRecordsVariablesAndContinuations() {
        let text = """
        set DtDbVersion=1.0
        set TOP=Top
        # коментар
        CONTROL Clock
        {
            TYPE            clock
            CONTAINER_NAME  ${TOP}
            CONTAINER_TYPE  BOX
            ICON            $HOME/icon \\
                            tail
        }
        BOX Top {
            CONTAINER_NAME Main
        }
        """
        var d: [FpDiagnostic] = []
        let recs = reader.parse(text, source: "t.fp", diagnostics: &d)
        XCTAssertTrue(d.isEmpty, "\(d)")
        XCTAssertEqual(recs.count, 2)
        XCTAssertEqual(recs[0].kind, "CONTROL")
        XCTAssertEqual(recs[0].name, "Clock")
        XCTAssertEqual(recs[0].value("CONTAINER_NAME"), "Top")
        XCTAssertEqual(recs[0].value("ICON"), "/home/ivan/icon tail")
        XCTAssertEqual(recs[1].kind, "BOX")
    }

    func testReportsUnterminatedRecord() {
        var d: [FpDiagnostic] = []
        _ = reader.parse("CONTROL X\n{\n TYPE icon\n", source: "bad.fp", diagnostics: &d)
        XCTAssertEqual(d.count, 1)
    }

    func testLineEndsAndContinuations() {
        var d: [FpDiagnostic] = []
        let recs = reader.parse("# a \\\r\nstill a comment\r\nACTION One {\r\n EXEC a \\ \r\n\t b\\\r\n c\r}\rACTION Two\n{\n}",
                                source: "x.dt", diagnostics: &d)
        XCTAssertTrue(d.isEmpty, "\(d)")
        XCTAssertEqual(recs.map(\.name), ["One", "Two"])
        XCTAssertEqual(recs.map(\.line), [3, 8])
        XCTAssertEqual(recs[0].fields, [FpField(keyword: "EXEC", value: "a bc", line: 4)])
    }

    func testReportsWhatDoesNotBelong() {
        var d: [FpDiagnostic] = []
        let recs = reader.parse("}\nALONE  {\nset NAME\nACTION A\nACTION B {\n}\n", source: "x", diagnostics: &d)
        XCTAssertEqual(recs.map(\.name), ["B"])
        XCTAssertEqual(d.map(\.line), [1, 2, 3, 5])
        XCTAssertEqual(d.map(\.severity), [.error, .error, .warning, .error])
    }

    func testUnknownVariableStaysLiteral() {
        XCTAssertEqual(reader.expand("a $NOPE b", vars: [:]), "a $NOPE b")
    }

    func testFieldParsers() {
        XCTAssertEqual(FpFieldParser.positionHints("first"), 0)
        XCTAssertEqual(FpFieldParser.positionHints("LAST"), 100)
        XCTAssertNil(FpFieldParser.positionHints("101"))
        XCTAssertEqual(FpFieldParser.bool("True"), true)
        XCTAssertNil(FpFieldParser.bool("yes"))
        let a = FpFieldParser.action("Dtfile \"/tmp/my dir\" b")
        XCTAssertEqual(a, PanelAction(name: "Dtfile", arguments: ["/tmp/my dir", "b"]))
    }
}

final class FpResolverTests: XCTestCase {
    private func rec(_ kind: String, _ name: String, _ fields: [String: String], src: String = "x") -> FpRecord {
        FpRecord(kind: kind, name: name,
                 fields: fields.sorted(by: { $0.key < $1.key }).map { FpField(keyword: $0.key, value: $0.value, line: 0) },
                 source: src, line: 0)
    }

    private func base() -> [FpRecord] {
        [
            rec("PANEL", "Main", ["PANEL_GEOMETRY": "+0-0"]),
            rec("BOX", "Top", ["CONTAINER_NAME": "Main"]),
            rec("BOX", "Stray", ["CONTAINER_NAME": "OtherPanel"]),
            rec("SWITCH", "Sw", ["CONTAINER_NAME": "Top", "POSITION_HINTS": "50", "NUMBER_OF_ROWS": "2"]),
            rec("CONTROL", "Clock", ["CONTAINER_NAME": "Top", "CONTAINER_TYPE": "BOX", "TYPE": "clock", "POSITION_HINTS": "1"]),
            rec("CONTROL", "Term", ["CONTAINER_NAME": "Top", "CONTAINER_TYPE": "BOX", "ICON": "Fpterm",
                                    "PUSH_ACTION": "Dtterm", "POSITION_HINTS": "last"]),
            rec("CONTROL", "Orphan", ["CONTAINER_NAME": "Stray", "CONTAINER_TYPE": "BOX"]),
            rec("SUBPANEL", "TermSub", ["CONTAINER_NAME": "Term", "TITLE": "Apps"]),
            rec("CONTROL", "Sub1", ["CONTAINER_NAME": "TermSub", "CONTAINER_TYPE": "SUBPANEL", "PUSH_ACTION": "Xterm"]),
            rec("CONTROL", "Busy", ["CONTAINER_NAME": "Sw", "CONTAINER_TYPE": "SWITCH", "TYPE": "busy"]),
        ]
    }

    func testBuildsTreeAndPrunesUnused() throws {
        let cfg = try FpResolver().resolve(records: base())
        XCTAssertEqual(cfg.panel.name, "Main")
        XCTAssertEqual(cfg.boxes.map(\.spec.name), ["Top"])
        XCTAssertEqual(cfg.boxes[0].controls.map(\.control.name), ["Clock", "Term"])
        XCTAssertEqual(cfg.boxes[0].controls[1].subpanel?.controls.map(\.name), ["Sub1"])
        XCTAssertEqual(cfg.workspaceSwitch?.controls.map(\.name), ["Busy"])
        XCTAssertEqual(cfg.boxes[0].controls[1].control.pushAction, PanelAction(name: "Dtterm"))
    }

    func testNoPanelThrows() {
        XCTAssertThrowsError(try FpResolver().resolve(records: []))
    }

    func testLastReadWinsWithoutLock() throws {
        var r = base()
        r.append(rec("CONTROL", "Term", ["CONTAINER_NAME": "Top", "CONTAINER_TYPE": "BOX", "ICON": "UserIcon",
                                         "POSITION_HINTS": "last"]))
        let cfg = try FpResolver().resolve(records: r)
        XCTAssertEqual(cfg.boxes[0].controls.last?.control.icon, "UserIcon")
    }

    func testEarliestLockedWins() throws {
        var r = base()
        r.removeAll { $0.kind == "CONTROL" && $0.name == "Term" }
        r.append(rec("CONTROL", "Term", ["CONTAINER_NAME": "Top", "CONTAINER_TYPE": "BOX", "ICON": "Sys", "LOCKED": "true"]))
        r.append(rec("CONTROL", "Term", ["CONTAINER_NAME": "Top", "CONTAINER_TYPE": "BOX", "ICON": "User"]))
        let cfg = try FpResolver().resolve(records: r)
        let term = cfg.boxes[0].controls.first { $0.control.name == "Term" }
        XCTAssertEqual(term?.control.icon, "Sys")
    }

    func testDeleteRemovesUnlockedDuplicates() throws {
        var r = base()
        r.append(rec("CONTROL", "Term", ["CONTAINER_NAME": "Top", "CONTAINER_TYPE": "BOX", "DELETE": "true"]))
        let cfg = try FpResolver().resolve(records: r)
        XCTAssertEqual(cfg.boxes[0].controls.map(\.control.name), ["Clock"])
        XCTAssertNil(cfg.boxes[0].controls.first?.subpanel)
    }

    func testPositionHintsSortIsStable() throws {
        let recs = [
            rec("PANEL", "P", [:]), rec("BOX", "B", ["CONTAINER_NAME": "P"]),
            rec("CONTROL", "c", ["CONTAINER_NAME": "B", "CONTAINER_TYPE": "BOX", "POSITION_HINTS": "5"]),
            rec("CONTROL", "a", ["CONTAINER_NAME": "B", "CONTAINER_TYPE": "BOX", "POSITION_HINTS": "1"]),
            rec("CONTROL", "b", ["CONTAINER_NAME": "B", "CONTAINER_TYPE": "BOX", "POSITION_HINTS": "1"]),
        ]
        let cfg = try FpResolver().resolve(records: recs)
        XCTAssertEqual(cfg.boxes[0].controls.map(\.control.name), ["a", "b", "c"])
    }

    func testPanelSelectionQuirkPrefersLastLockedElseFirst() {
        XCTAssertEqual(FpResolver.pickLockedOrFirst([false, false, false]), 0)
        XCTAssertEqual(FpResolver.pickLockedOrFirst([false, true, false]), 1)
        XCTAssertEqual(FpResolver.pickLockedOrFirst([true, false, true]), 2)
    }

    func testLayoutPutsSwitchByPositionHints() throws {
        let cfg = try FpResolver().resolve(records: base())
        let m = PanelMetrics.make(resolution: .high, displayWidth: 1920, showLabels: false)
        let layout = PanelLayout.compute(cfg, metrics: m, workspaceCount: 4)
        let order = layout.items.compactMap { item -> String? in
            switch item.kind {
            case .control(let b, let i): return cfg.boxes[b].controls[i].control.name
            case .workspace(let i) where i == 0: return "ws"
            default: return nil
            }
        }
        XCTAssertEqual(order, ["Clock", "ws", "Term"])
        XCTAssertGreaterThan(layout.width, 0)
    }

    func testDockLayoutHasOnlyWindowsNextToLaunch() {
        let layout = PanelLayout.dock(workspaceCount: 4, displayWidth: 1000, activeWindowCount: 8)

        XCTAssertEqual(layout.width, 1000)
        let workspaces = layout.items.compactMap { item -> PixelRect? in
            if case .workspace = item.kind { return item.rect }
            return nil
        }
        XCTAssertEqual(Set(workspaces.map(\.x)).count, 2, "four workspaces make two columns")
        XCTAssertEqual(Set(workspaces.map(\.y)).count, 2, "and two rows")

        let windows = layout.items.compactMap { item -> (Int, PixelRect)? in
            if case .activeWindow(let index) = item.kind { return (index, item.rect) }
            return nil
        }
        XCTAssertEqual(windows.map(\.0), Array(0..<8))
        XCTAssertEqual(windows[0].1.x, windows[1].1.x)
        XCTAssertGreaterThan(windows[1].1.y, windows[0].1.y)
        XCTAssertGreaterThan(windows[2].1.x, windows[0].1.x)
        XCTAssertLessThanOrEqual(windows[7].1.maxX, workspaces.map(\.x).min() ?? 0)

        XCTAssertTrue(layout.items.contains { if case .startButton = $0.kind { return true }; return false })
        XCTAssertTrue(layout.items.contains { if case .clock = $0.kind { return true }; return false })
        XCTAssertFalse(layout.items.contains { if case .control = $0.kind { return true }; return false })
        XCTAssertFalse(layout.items.contains { if case .handle = $0.kind { return true }; return false })
    }
}

final class WindowButtonGridTests: XCTestCase {
    func testOneRowWhileTheButtonsFit() {
        let few = WindowButtonGrid(count: 3, width: 700)
        XCTAssertEqual(few.rows, 1)
        XCTAssertEqual(few.cellWidth, 200)
        XCTAssertEqual(few.cell(2, x: 100).x, 500)

        let many = WindowButtonGrid(count: 7, width: 700)
        XCTAssertEqual(many.rows, 2)
        XCTAssertEqual(many.columns, 4)
        XCTAssertEqual(many.cell(6, x: 0).maxX, 700)
        XCTAssertEqual(WindowButtonGrid(count: 0, width: 0).columns, 1)
    }
}

final class ActionAndIconTests: XCTestCase {
    func testMessageActionRunsThroughDtaction() {
        var diagnostics: [FpDiagnostic] = []
        let records = FpReader().parse("""
        ACTION Dtmail
        {
            TYPE MESSAGE
            MSG_OPERATION Display
        }
        """, source: "test.dt", diagnostics: &diagnostics)
        let registry = ActionRegistry(records: records)
        XCTAssertEqual(registry.shellCommand(for: PanelAction(name: "Dtmail", arguments: ["a b"])),
                       "/usr/dt/bin/dtaction 'Dtmail' 'a b'")
        XCTAssertEqual(registry.shellCommand(for: PanelAction(name: "xterm", arguments: [])), "'xterm'")
    }

    func testActionSubstitution() {
        let reg = ActionRegistry(records: [
            FpRecord(kind: "ACTION", name: "Edit", fields: [
                FpField(keyword: "TYPE", value: "COMMAND", line: 0),
                FpField(keyword: "EXEC_STRING", value: "/usr/bin/pad %(File)Arg_1\"Файл:\"%", line: 0)], source: "", line: 0),
            FpRecord(kind: "ACTION", name: "Alias", fields: [
                FpField(keyword: "TYPE", value: "MAP", line: 0),
                FpField(keyword: "MAP_ACTION", value: "Edit", line: 0)], source: "", line: 0),
        ])
        XCTAssertEqual(reg.shellCommand(for: PanelAction(name: "Alias", arguments: ["it's"])),
                       "/usr/bin/pad 'it'\\''s'")
        XCTAssertEqual(reg.shellCommand(for: PanelAction(name: "xterm", arguments: ["-e", "top"])),
                       "'xterm' '-e' 'top'")
    }

    func testXpmDecode() {
        let xpm = """
        /* XPM */
        static char * t[] = {
        "3 2 3 1",
        "a c #FF0000",
        "b c None",
        "c c gray50 m white",
        "abc",
        "cba"};
        """
        let img = XpmDecoder.decode(xpm)
        XCTAssertEqual(img?.width, 3)
        XCTAssertEqual(img?.height, 2)
        XCTAssertEqual(img?.pixels[0], RGBA(r: 255, g: 0, b: 0))
        XCTAssertEqual(img?.pixels[1].a, 0)
        XCTAssertEqual(img?.pixels[2], RGBA(r: 127, g: 127, b: 127))
    }

    func testXbmDecode() {
        let xbm = """
        #define t_width 8
        #define t_height 2
        static unsigned char t_bits[] = { 0x01, 0x80 };
        """
        let img = XbmDecoder.decode(xbm)
        XCTAssertEqual(img?.pixels[0].a, 255)   // най-младшият бит е най-левият пиксел
        XCTAssertEqual(img?.pixels[1].a, 0)
        XCTAssertEqual(img?.pixels[8 + 7].a, 255)
    }

    func testDateFormat() {
        let d = Date(timeIntervalSince1970: 0)
        XCTAssertFalse(DateFormatting.format(d, nil).isEmpty)
        XCTAssertEqual(DateFormatting.format(d, "%Y").count, 4)
    }

    func testFileStatus() throws {
        let path = NSTemporaryDirectory() + "dtpanel-test-\(UUID().uuidString)"
        XCTAssertFalse(FileStatus(path: path).hasContent)
        try "mail".write(toFile: path, atomically: true, encoding: .utf8)
        XCTAssertTrue(FileStatus(path: path).hasContent)
        try? FileManager.default.removeItem(atPath: path)
    }
}
