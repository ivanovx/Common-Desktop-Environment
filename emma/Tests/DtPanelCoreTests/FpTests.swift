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
}

final class PanelLayoutTests: XCTestCase {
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
}
