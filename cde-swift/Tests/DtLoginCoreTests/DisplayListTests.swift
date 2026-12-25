import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

final class DisplayListTests: XCTestCase {
    private func makeList() -> DisplayList { DisplayList(logger: Logger()) }

    func testNewAndFind() {
        let list = makeList()
        XCTAssertFalse(list.anyDisplaysLeft)
        let a = list.new(name: ":0", displayClass: "Local")!
        let b = list.new(name: ":1", displayClass: nil)!
        XCTAssertTrue(list.anyDisplaysLeft)
        XCTAssertEqual(list.displays.map(\.name), [":1", ":0"])   // най-новият е първи

        XCTAssertEqual(a.status, .notRunning)
        XCTAssertEqual(a.pid, -1)
        XCTAssertEqual(a.serverPid, -1)
        XCTAssertEqual(a.state, .newEntry)

        a.pid = 100
        b.serverPid = 200
        b.sessionID = 7
        XCTAssertTrue(list.find(name: ":0") === a)
        XCTAssertTrue(list.find(pid: 100) === a)
        XCTAssertTrue(list.find(serverPid: 200) === b)
        XCTAssertTrue(list.find(sessionID: 7) === b)
        XCTAssertNil(list.find(name: ":9"))
    }

    func testFindByAddressOnlyXdmcp() {
        let list = makeList()
        let addr = NetAddress(family: AF_INET, port: [0x17, 0x70], address: [10, 0, 0, 5])

        let xdmcp = list.new(name: "pc:0", displayClass: nil)!
        xdmcp.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)
        xdmcp.from = addr
        xdmcp.displayNumber = 3

        let file = list.new(name: ":0", displayClass: nil)!
        file.from = addr
        file.displayNumber = 3

        XCTAssertTrue(list.find(address: addr, displayNumber: 3) === xdmcp)
        XCTAssertNil(list.find(address: addr, displayNumber: 4))
    }

    func testForEachMayRemove() {
        let list = makeList()
        list.new(name: ":0", displayClass: nil)
        list.new(name: ":1", displayClass: nil)
        list.forEach { list.remove($0) }
        XCTAssertFalse(list.anyDisplaysLeft)
    }

    func testRemoveUnlinksAuthFileAndSignalsSuspended() {
        let list = makeList()
        var signalled = false
        list.onSuspendedDisplayRemoved = { signalled = true }

        let path = "/tmp/dtlogin-auth-\(getpid())"
        close(open(path, O_CREAT | O_WRONLY, 0o600))
        let d = list.new(name: ":0", displayClass: nil)!
        var r = DisplayResources()
        r.authFile = path
        d.resources = r
        d.status = .suspended

        list.remove(d)
        XCTAssertNotEqual(access(path, F_OK), 0)
        XCTAssertTrue(signalled)
        XCTAssertTrue(list.displays.isEmpty)
    }

    func testLanguageLivesInSharedBuffer() {
        let list = makeList()
        let d = list.new(name: ":0", displayClass: nil)!
        XCTAssertEqual(d.language, "")

        d.language = "de_DE"
        XCTAssertEqual(d.resources.language, "de_DE")

        var r = d.resources
        r.language = "fr_FR"
        d.resources = r
        XCTAssertEqual(d.language, "fr_FR")

        d.language = String(repeating: "x", count: 80)
        XCTAssertEqual(d.language.count, ResourceLoader.languageSize)
    }

    func testLoaderUsesDisplayLanguage() {
        let loader = ResourceLoader(argv: ["dtlogin"], logger: Logger())
        let list = makeList()
        let d = list.new(name: ":0", displayClass: nil)!
        d.language = "ja_JP"
        d.resources = loader.loadDisplayResources(displayName: d.name, displayClass: nil,
                                                  current: d.resources)
        XCTAssertEqual(d.language, "ja_JP")    // непразният език се запазва
    }
}
