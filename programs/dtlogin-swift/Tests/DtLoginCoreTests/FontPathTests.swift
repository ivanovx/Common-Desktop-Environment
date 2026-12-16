import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

private final class FakeServer: FontPathServer {
    var path: [String]?
    var set: [String]?
    init(_ path: [String]?) { self.path = path }
    func fontPath() -> [String]? { set ?? path }
    func setFontPath(_ paths: [String]) { set = paths }
}

final class FontPathTests: XCTestCase {
    private var files: [String] = []
    override func tearDown() { files.forEach { unlink($0) } }

    private func tempFile(_ text: String) -> String {
        let path = "/tmp/dtlogin-sys-\(getpid())-\(files.count)"
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        writeAll(fd: fd, text)
        close(fd)
        files.append(path)
        return path
    }

    func testSysParms() {
        let path = tempFile("""
        # коментар
           TZ=MST7MDT
        export FONT_PATH_HEAD=/a,/b; FONT_PATH_TAIL=/z
        FONT_PATH_HEAD=/ignored
        """)
        let p = SysParms.read(path: path)
        XCTAssertEqual(p.timeZone, "MST7MDT")
        XCTAssertEqual(p.fontPathHead, "/a,/b")
        XCTAssertEqual(p.fontPathTail, "/z")
    }

    func testSysParmsSkipsLeadingDelimitersAndRejectsRelativePath() {
        let path = tempFile("TZ= ; UTC\n")
        XCTAssertEqual(SysParms.read(path: path).timeZone, "UTC")
        XCTAssertEqual(SysParms.read(path: "relative/file"), SysParms())
        XCTAssertEqual(SysParms.read(path: "/nonexistent/file"), SysParms())
        XCTAssertEqual(SysParms.read(path: nil), SysParms())
    }

    func testLoaderReadsTimeZoneFromSysParms() {
        let path = tempFile("TZ=Europe/Sofia\n")
        let root = "/tmp/dtlogin-no-config-\(getpid())"
        var d = ResourceDefaults()
        d.sysParmsFile = path
        d.paths.configurationTop = root
        d.paths.installationTop = root
        let loader = ResourceLoader(argv: ["dtlogin"], defaults: d, logger: Logger())
        loader.initResources()
        loader.loadDMResources()
        XCTAssertEqual(loader.config.timeZone, "Europe/Sofia")
    }

    func testSamePath() {
        XCTAssertTrue(FontPath.samePath("/usr//share/fonts/", "/usr/share/fonts"))
        XCTAssertFalse(FontPath.samePath("/", ""))
        XCTAssertTrue(FontPath.samePath("/", "//"))
        XCTAssertFalse(FontPath.samePath("/x", "x"))
    }

    func testSeparateParts() {
        XCTAssertEqual(FontPath.separateParts("/a,,/b,"), ["/a", "/b"])
        XCTAssertEqual(FontPath.separateParts(nil), [])
        XCTAssertEqual(FontPath.separateParts(""), [])
    }

    func testMerge() {
        let merged = FontPath.merge(current: ["/x/", "/b", "/y", "/z"],
                                    heads: ["/a", "/b"], tails: ["/z"])
        XCTAssertEqual(merged, ["/a", "/b", "/x/", "/y", "/z"])
        XCTAssertEqual(FontPath.merge(current: ["/x//"], heads: ["/x"], tails: []), ["/x"])
    }

    private func local() -> ManagedDisplay {
        DisplayList(logger: Logger()).new(name: ":0", displayClass: nil)!
    }

    func testApplyHeadFromResource() {
        let server = FakeServer(["/x", "/y"])
        let ok = FontPath.apply(display: local(), server: server, headResource: "/h",
                                tailResource: nil, sysParmsFile: nil, logger: Logger())
        XCTAssertTrue(ok)
        XCTAssertEqual(server.set, ["/h", "/x", "/y"])
    }

    func testApplySysParmsBeatsResource() {
        let path = tempFile("FONT_PATH_TAIL=/t\n")
        let server = FakeServer(["/x"])
        FontPath.apply(display: local(), server: server, headResource: nil,
                       tailResource: "/ignored", sysParmsFile: path, logger: Logger())
        XCTAssertEqual(server.set, ["/x", "/t"])
    }

    func testApplyNothingToDo() {
        let server = FakeServer(["/x"])
        XCTAssertTrue(FontPath.apply(display: local(), server: server, headResource: "",
                                     tailResource: nil, sysParmsFile: nil, logger: Logger()))
        XCTAssertNil(server.set)
    }

    func testApplyForeignAndUnreadable() {
        let foreign = local()
        foreign.displayType = DisplayType(location: .foreign)
        let s1 = FakeServer(["/x"])
        XCTAssertFalse(FontPath.apply(display: foreign, server: s1, headResource: "/h",
                                      tailResource: nil, sysParmsFile: nil, logger: Logger()))
        XCTAssertNil(s1.set)

        let s2 = FakeServer(nil)
        XCTAssertFalse(FontPath.apply(display: local(), server: s2, headResource: "/h",
                                      tailResource: nil, sysParmsFile: nil, logger: Logger()))
    }
}
