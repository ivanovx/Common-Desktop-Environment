import DesktopModel
import XCTest
@testable import DtFileCore

final class DesktopTests: XCTestCase {
    private var root = ""
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = NSTemporaryDirectory() + "dtdesktop-\(UUID().uuidString)"
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? fm.removeItem(atPath: root) }

    private func write(_ path: String, _ text: String = "x") {
        let full = root + "/" + path
        try? fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: full, contents: Data(text.utf8))
    }

    private func read(_ path: String) -> String? {
        fm.contents(atPath: root + "/" + path).map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: Clipboard

    func testClipboardFormatsRoundTrip() throws {
        let files = FileClipboard(paths: ["/tmp/с интервал.txt", "/a/100%#?.b"], move: true)
        let gnome = try XCTUnwrap(files.data(for: FileClipboard.gnomeTarget))
        XCTAssertTrue(String(decoding: gnome, as: UTF8.self).hasPrefix("cut\nfile:///tmp/%D1%81%20"))
        XCTAssertEqual(FileClipboard.parse(target: FileClipboard.gnomeTarget, bytes: gnome), files)
        let list = try XCTUnwrap(files.data(for: FileClipboard.uriListTarget))
        XCTAssertEqual(FileClipboard.parse(target: FileClipboard.uriListTarget, bytes: list),
                       FileClipboard(paths: files.paths, move: false))
        XCTAssertEqual(files.data(for: "UTF8_STRING"), Array("/tmp/с интервал.txt\n/a/100%#?.b".utf8))
        XCTAssertNil(files.data(for: "image/png"))
    }

    func testClipboardRejectsForeignData() {
        XCTAssertNil(FileClipboard.parse(target: FileClipboard.uriListTarget, bytes: Array("https://example.org/a\r\n".utf8)))
        XCTAssertNil(FileClipboard.parse(target: FileClipboard.gnomeTarget, bytes: Array("hello".utf8)))
        XCTAssertNil(FileClipboard.path("file://elsewhere.example/a"))
        XCTAssertEqual(FileClipboard.path("file://localhost/a%20b"), "/a b")
        XCTAssertEqual(FileClipboard.path("file:/a"), "/a")
        XCTAssertNil(FileClipboard.path("file:///a%00b"))
    }

    // MARK: Transfer

    func testCopyNeverOverwrites() {
        write("from/a.txt", "new"); write("to/a.txt", "old")
        let result = FileTransfer.perform([root + "/from/a.txt"], into: root + "/to", mode: .copy)
        XCTAssertEqual(result.created, [root + "/to/a_1.txt"])
        XCTAssertEqual(read("to/a.txt"), "old"); XCTAssertEqual(read("to/a_1.txt"), "new")
        XCTAssertEqual(read("from/a.txt"), "new")
    }

    func testCopyInPlaceDuplicatesAndMoveInPlaceDoesNothing() {
        write("d/sub/f", "1")
        XCTAssertEqual(FileTransfer.perform([root + "/d/sub"], into: root + "/d", mode: .copy).created,
                       [root + "/d/sub_1"])
        XCTAssertEqual(read("d/sub_1/f"), "1")
        let moved = FileTransfer.perform([root + "/d/sub"], into: root + "/d", mode: .move)
        XCTAssertEqual(moved, FileTransfer.Result())
        XCTAssertEqual(read("d/sub/f"), "1")
    }

    func testMoveFolderAndLink() throws {
        write("d/sub/f", "1"); write("t/x")
        XCTAssertEqual(FileTransfer.perform([root + "/d/sub"], into: root + "/t", mode: .move).created, [root + "/t/sub"])
        XCTAssertNil(read("d/sub/f")); XCTAssertEqual(read("t/sub/f"), "1")
        let link = FileTransfer.perform([root + "/t/x"], into: root + "/d", mode: .link)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: link.created[0]), root + "/t/x")
    }

    func testFolderIsNotPlacedInsideItself() throws {
        write("d/sub/f", "1")
        try fm.createSymbolicLink(atPath: root + "/alias", withDestinationPath: root + "/d/sub")
        for target in ["/d", "/d/sub", "/alias"] {
            for mode in [FileTransfer.Mode.move, .copy] {
                let result = FileTransfer.perform([root + "/d"], into: root + target, mode: mode)
                XCTAssertEqual(result.errors.count, 1, "\(target) \(mode)")
            }
        }
        XCTAssertEqual(read("d/sub/f"), "1")
        XCTAssertEqual(FileTransfer.perform([root + "/none"], into: root, mode: .copy).errors.count, 1)
    }

    func testMakeFileKeepsExisting() throws {
        write("a.txt", "old")
        XCTAssertThrowsError(try FileOps.makeFile(root + "/a.txt"))
        XCTAssertEqual(read("a.txt"), "old")
        XCTAssertEqual(FileOps.freePath(in: root, name: "a.txt"), root + "/a_1.txt")
    }

    // MARK: Text

    func testTextEditor() {
        var editor = TextEditor(fileName: "снимка.tar.gz", isDirectory: false)
        XCTAssertEqual(editor.selection, 0..<10)
        editor.insert("a"); XCTAssertEqual(editor.text, "a.gz"); XCTAssertEqual(editor.caret, 1)
        editor.backspace(); editor.deleteForward(); XCTAssertEqual(editor.text, "gz")
        editor.end(); editor.left(extending: true); editor.insert("о\n"); XCTAssertEqual(editor.text, "gо")
        editor.selectAll(); editor.left(); XCTAssertEqual(editor.caret, 0); XCTAssertTrue(editor.selection.isEmpty)
        editor.backspace(); XCTAssertEqual(editor.text, "gо")
        XCTAssertEqual(TextEditor(fileName: "v1.2", isDirectory: true).selection, 0..<4)
        XCTAssertEqual(TextEditor(fileName: ".profile", isDirectory: false).selection, 0..<8)
    }

    func testKeyText() {
        XCTAssertEqual(KeyText.text(keysym: 0x61), "a")
        XCTAssertEqual(KeyText.text(keysym: 0x6C1), "а"); XCTAssertEqual(KeyText.text(keysym: 0x6E1), "А")
        XCTAssertEqual(KeyText.text(keysym: 0x6DD), "щ"); XCTAssertEqual(KeyText.text(keysym: 0x6DF), "ъ")
        XCTAssertEqual(KeyText.text(keysym: 0x0100_045D), "ѝ")
        XCTAssertNil(KeyText.text(keysym: 0xFF0D)); XCTAssertEqual(KeyText.text(keysym: 0xFFB1), "1")
    }

    // MARK: Layout

    private typealias Cell = DesktopLayout.Cell

    func testLayoutFillsColumnsAndKeepsPlaces() {
        var layout = DesktopLayout(columns: 3, rows: 2, cells: ["c": Cell(column: 2, row: 1), "gone": Cell(column: 0, row: 0)])
        layout.update(names: ["a", "b", "c", "d"])
        XCTAssertEqual(layout.cells, ["a": Cell(column: 0, row: 0), "b": Cell(column: 0, row: 1),
                                      "c": Cell(column: 2, row: 1), "d": Cell(column: 1, row: 0)])
        layout.update(names: ["b", "c", "d"])
        XCTAssertEqual(layout.cells["d"], Cell(column: 1, row: 0))
        // Fewer cells: everything still has its own place.
        layout.update(names: ["a", "b", "c", "d"], columns: 1, rows: 1)
        XCTAssertEqual(Set(layout.cells.values).count, 4)
    }

    func testLayoutMove() {
        var layout = DesktopLayout(columns: 4, rows: 4)
        layout.update(names: ["a", "b", "c"])
        layout.move(["a", "b"], columns: 1, rows: 1)
        XCTAssertEqual(layout.cells["a"], Cell(column: 1, row: 1)); XCTAssertEqual(layout.cells["b"], Cell(column: 1, row: 2))
        layout.move(["c"], columns: 1, rows: 0) // onto b
        XCTAssertNotEqual(layout.cells["c"], layout.cells["b"])
        XCTAssertEqual(Set(layout.cells.values).count, 3)
        layout.move(["a"], columns: -50, rows: 50)
        XCTAssertEqual(layout.cells["a"], Cell(column: 0, row: 3))
        layout.place(["n"], near: Cell(column: 0, row: 3))
        XCTAssertEqual(Set(layout.cells.values).count, 4)
        XCTAssertEqual(layout.neighbour(of: "a", columns: 1, rows: 0), "n") // пуснат до „a“
        XCTAssertNil(layout.neighbour(of: "a", columns: -1, rows: 0))
    }

    // MARK: Settings

    func testSettingsAndFolders() throws {
        let file = root + "/.dt/dtfile/desktop.json"
        var settings = DesktopSettings()
        settings.wallpaper = "/x.jpg"; settings.icons = [":home": Cell(column: 1, row: 2)]
        try settings.save(to: file)
        XCTAssertEqual(DesktopSettings.load(from: file), settings)
        write("partial.json", "{\"wallpaperMode\":\"tile\"}")
        XCTAssertEqual(DesktopSettings.load(from: root + "/partial.json")?.wallpaperMode, "tile")
        XCTAssertEqual(DesktopSettings.load(from: root + "/partial.json")?.color, DesktopSettings().color)

        XCTAssertEqual(DesktopFolder.path(home: root), root + "/Desktop")
        write(".config/user-dirs.dirs", "# c\nXDG_DESKTOP_DIR=\"$HOME/Работен плот\"\n")
        XCTAssertEqual(DesktopFolder.path(home: root), root + "/Работен плот")
        write(".config/user-dirs.dirs", "XDG_DESKTOP_DIR=\"$HOME/\"\n")
        XCTAssertEqual(DesktopFolder.path(home: root), root + "/Desktop")
    }

    func testDesktopOptionAndTrashState() throws {
        XCTAssertTrue(try DtFileOptions.parse(["-desktop"]).desktop)
        let trash = TrashCan(home: root)
        XCTAssertTrue(trash.isEmpty)
        write("a"); try trash.trash([root + "/a"]); XCTAssertFalse(trash.isEmpty)
        try trash.empty(); XCTAssertTrue(trash.isEmpty)
    }
}
