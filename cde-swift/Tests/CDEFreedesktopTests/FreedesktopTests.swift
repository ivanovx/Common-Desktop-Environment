import CDEFreedesktop
import Foundation
import XCTest

final class FreedesktopTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        root = NSTemporaryDirectory() + "cde-xdg-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: root) }

    private func write(_ name: String, _ text: String) throws {
        let path = root + "/" + name
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: false, encoding: .utf8)
    }

    private func entry(_ lines: String) throws -> DesktopEntry {
        try XCTUnwrap(DesktopEntry("[Desktop Entry]\nType=Application\n" + lines, id: "a.desktop", path: "/x/a.desktop"))
    }

    func testKeyFile() {
        let file = KeyFile("# c\r\n[A]\r\nx = 1 \r\nx=2\n[B]\ny=a;b;\n")
        XCTAssertEqual(file.value("x", in: "A"), "1")
        XCTAssertEqual(file.list("y", in: "B"), ["a", "b"])
        XCTAssertNil(KeyFile("[A]\nx=1", groups: ["B"]).value("x", in: "A"))
        XCTAssertEqual(KeyFile.unescape("a\\sb\\\\"), "a b\\")
        XCTAssertNil(KeyFile.unescape("a\\q"))
    }

    func testCommand() throws {
        let files = ["/tmp/a b", "/tmp/c"]
        XCTAssertEqual(try entry("Exec=ed \"new window\" %F").arguments(files: files), ["ed", "new window", "/tmp/a b", "/tmp/c"])
        XCTAssertEqual(try entry("Exec=ed %f 100%%").arguments(files: files), ["ed", "/tmp/a b", "100%"])
        XCTAssertEqual(try entry("Exec=ed --at=%u").arguments(files: files), ["ed", "--at=file:///tmp/a%20b"])
        XCTAssertEqual(try entry("Exec=ed %U").arguments(), ["ed"])
        XCTAssertEqual(try entry("Name=N\nIcon=i\nExec=ed %i %c").arguments(), ["ed", "--icon", "i", "N"])
        XCTAssertEqual(try entry("Exec=ed \"open").arguments(), [])
        XCTAssertTrue(try entry("Exec=ed %f").takesFiles)
    }

    func testAutostart() throws {
        let head = "[Desktop Entry]\nType=Application\nExec=sh\n"
        try write("system/autostart/a.desktop", head)
        try write("system/autostart/b.desktop", head)
        try write("system/autostart/gnome.desktop", head + "OnlyShowIn=GNOME;Unity;\n")
        try write("system/autostart/cde.desktop", head + "OnlyShowIn=CDE;\n")
        try write("system/autostart/not.desktop", head + "NotShowIn=CDE;\n")
        try write("system/autostart/gone.desktop", head + "TryExec=/no/such/program\n")
        try write("system/autostart/off.desktop", head + "X-GNOME-Autostart-enabled=false\n")
        try write("system/autostart/readme.txt", head)
        try write("user/autostart/b.desktop", "[Desktop Entry]\nHidden=true\n")
        let entries = Autostart.entries(directories: [root + "/user", root + "/system"], desktops: ["CDE"],
                                        path: "/usr/bin:/bin")
        XCTAssertEqual(entries.map(\.id), ["a.desktop", "cde.desktop"])
    }

    func testTypes() {
        let types = MimeTypes(globs: ["""
        # comment
        50:application/gzip:*.gz
        50:application/x-compressed-tar:*.tar.gz
        50:text/x-c++src:*.C:cs
        50:text/x-csrc:*.c:cs
        50:text/x-makefile:makefile
        50:image/png:*.png
        10:text/x-readme:readme*
        """], subclasses: ["text/x-c++src text/x-csrc\ntext/x-csrc text/plain\nimage/svg+xml application/xml"])
        XCTAssertEqual(types.type(ofName: "a.tar.gz"), "application/x-compressed-tar")
        XCTAssertEqual(types.type(ofName: "a.gz"), "application/gzip")
        XCTAssertEqual(types.type(ofName: "A.PNG"), "image/png")
        XCTAssertEqual(types.type(ofName: "x.C"), "text/x-c++src")
        XCTAssertEqual(types.type(ofName: "x.c"), "text/x-csrc")
        XCTAssertEqual(types.type(ofName: "Makefile"), "text/x-makefile")
        XCTAssertEqual(types.type(ofName: "README.first"), "text/x-readme")
        XCTAssertNil(types.type(ofName: "unknown"))
        XCTAssertEqual(types.ancestry("text/x-c++src"), ["text/x-c++src", "text/x-csrc", "text/plain"])
        XCTAssertEqual(types.ancestry("text/x-new"), ["text/x-new", "text/plain"])
    }

    func testApplications() throws {
        for name in ["viewer", "editor", "other"] {
            try write("data/applications/\(name).desktop", "[Desktop Entry]\nType=Application\nName=\(name)\nExec=sh %f\n")
        }
        try write("data/applications/kde/kate.desktop", "[Desktop Entry]\nType=Application\nName=kate\nExec=sh %f\n")
        try write("data/applications/gone.desktop", "[Desktop Entry]\nType=Application\nExec=/no/such/program\n")
        try write("data/applications/mimeinfo.cache",
                  "[MIME Cache]\nimage/png=gone.desktop;other.desktop;viewer.desktop;\ntext/plain=kde-kate.desktop;\n")
        let directories = BaseDirectories(configuration: [root + "/config"], data: [root + "/data"])
        func names(_ types: [String]) -> [String] {
            MimeApplications(directories: directories, path: "/usr/bin:/bin").applications(for: types).map(\.name)
        }
        XCTAssertEqual(names(["image/png"]), ["other", "viewer"])
        XCTAssertEqual(names(["text/x-csrc", "text/plain"]), ["kate"])
        try write("config/mimeapps.list", """
        [Default Applications]
        image/png=viewer.desktop
        [Added Associations]
        image/png=editor.desktop;
        [Removed Associations]
        image/png=other.desktop;
        """)
        XCTAssertEqual(names(["image/png"]), ["viewer", "editor"])
        XCTAssertNil(MimeApplications(directories: directories, path: "/bin").defaultApplication(for: ["a/b"]))
    }
}
