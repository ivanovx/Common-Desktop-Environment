import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

private struct FakeUsers: UserDatabase {
    var users: [String: PasswdEntry]
    func passwd(named name: String) -> PasswdEntry? { users[name] }
    func shadowHash(named name: String) -> String? { nil }
}

private struct FakeGroups: GroupDatabase {
    var groups: [GroupEntry]
    func allGroups() -> [GroupEntry] { groups }
}

final class VerifyTests: XCTestCase {
    private var root = ""

    override func setUp() {
        var template = Array("/tmp/dtlogin-verify-XXXXXX".utf8CString)
        root = template.withUnsafeMutableBufferPointer {
            String(cString: mkdtemp($0.baseAddress!)!)
        }
        mkdir(root + "/.dt", 0o755)
        mkdir(root + "/.dt/sessions", 0o755)
    }

    override func tearDown() {
        for f in [".dt/sessions/lastsession", "run.sh", "plain.txt"] { unlink("\(root)/\(f)") }
        rmdir(root + "/.dt/sessions"); rmdir(root + "/.dt"); rmdir(root)
    }

    private func write(_ name: String, _ text: String, mode: mode_t = 0o644) -> String {
        let path = "\(root)/\(name)"
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, mode)
        writeAll(fd: fd, text)
        close(fd)
        chmod(path, mode)
        return path
    }

    private func makeVerifier(db: ResourceDatabase? = nil, languageList: String = "C en_US",
                              env: [String: String] = ["EXP": "1"]) -> Verifier {
        var config = DmConfig()
        config.exportList = ["EXP"]
        config.timeZone = "UTC"
        let bob = PasswdEntry(name: "bob", passwd: "x", uid: 1000, gid: 100, dir: root, shell: "/bin/sh")
        return Verifier(config: config, languageList: languageList, resourceDB: db,
                        environment: { env[$0] },
                        users: FakeUsers(users: ["bob": bob]),
                        groups: FakeGroups(groups: [
                            GroupEntry(gid: 100, name: "users", members: []),
                            GroupEntry(gid: 27, name: "sudo", members: ["bob"]),
                            GroupEntry(gid: 100, name: "dup", members: ["bob"]),
                            GroupEntry(gid: 50, name: "staff", members: ["alice"]),
                            GroupEntry(gid: 28, name: "video", members: ["alice", "bob"]),
                        ]),
                        logger: Logger())
    }

    private func display(sessionType: Int = 0, _ configure: (inout DisplayResources) -> Void = { _ in })
        -> ManagedDisplay
    {
        let d = DisplayList(logger: Logger()).new(name: ":0", displayClass: nil)!
        var r = DisplayResources()
        r.session = "/usr/dt/bin/Xsession -foo"
        r.userPath = "/u/bin"
        r.systemPath = "/s/bin"
        r.systemShell = "/bin/ksh"
        configure(&r)
        d.resources = r
        d.sessionType = sessionType
        return d
    }

    // MARK: Verify

    func testUnknownAndEmptyUserFail() {
        let v = makeVerifier()
        XCTAssertNil(v.verify(display: display(), greet: GreetInfo(name: "ghost")))
        XCTAssertNil(v.verify(display: display(), greet: GreetInfo(name: "")))
    }

    func testBasicResult() {
        let info = makeVerifier().verify(display: display(), greet: GreetInfo(name: "bob"))!
        XCTAssertEqual(info.uid, 1000)
        XCTAssertEqual(info.groups, [100, 27, 28])            // първа е gid; повторенията се пропускат
        XCTAssertEqual(info.argv, ["/usr/dt/bin/Xsession", "-foo"])
    }

    func testArgvDefaultsAndGreetString() {
        let v = makeVerifier()
        XCTAssertEqual(v.verify(display: display(), greet: GreetInfo(name: "bob", string: "extra a"))!.argv,
                       ["/usr/dt/bin/Xsession", "-foo", "extra", "a"])
        XCTAssertEqual(v.verify(display: display { $0.session = nil }, greet: GreetInfo(name: "bob"))!.argv,
                       ["xsession"])
        XCTAssertEqual(v.verify(display: display { $0.session = nil },
                                greet: GreetInfo(name: "bob", string: "s"))!.argv, ["s"])
        XCTAssertEqual(v.verify(display: display(sessionType: Notify.dt), greet: GreetInfo(name: "bob"))!.argv,
                       ["/usr/dt/bin/Xsession", "-foo"])
        XCTAssertEqual(v.verify(display: display(sessionType: Notify.failsafe),
                                greet: GreetInfo(name: "bob"))!.argv, ["xsession"])   // default: без сесия
    }

    func testAlternateDesktops() {
        let db = ResourceDatabase(string: "Dtlogin*altDtStart2: /opt/dt2 -x\n")
        let v = makeVerifier(db: db)
        XCTAssertEqual(v.verify(display: display(sessionType: Notify.altDts + 2),
                                greet: GreetInfo(name: "bob"))!.argv, ["/opt/dt2", "-x"])
        // липсващ номер: пада към сесията
        XCTAssertEqual(v.verify(display: display(sessionType: Notify.altDts + 3),
                                greet: GreetInfo(name: "bob"))!.argv, ["/usr/dt/bin/Xsession", "-foo"])
        // без ресурси
        XCTAssertEqual(makeVerifier().verify(display: display(sessionType: Notify.altDts + 2),
                                             greet: GreetInfo(name: "bob"))!.argv,
                       ["/usr/dt/bin/Xsession", "-foo"])
        // над ALT_DTS+: sessionType > 20 се третира като ALT_DTS
        XCTAssertEqual(v.verify(display: display(sessionType: 2 + 20), greet: GreetInfo(name: "bob"))!.argv,
                       ["/opt/dt2", "-x"])
    }

    func testLastSessionFileWithoutNewlineIsUsed() {
        let script = write("run.sh", "#!/bin/sh\n", mode: 0o755)
        _ = write(".dt/sessions/lastsession", script)               // БЕЗ нов ред
        let info = makeVerifier().verify(display: display(sessionType: Notify.lastDt),
                                         greet: GreetInfo(name: "bob"))!
        XCTAssertEqual(info.argv, [script])
    }

    func testLastSessionFileWithNewlineIsIgnoredLikeInC() {
        let script = write("run.sh", "#!/bin/sh\n", mode: 0o755)
        _ = write(".dt/sessions/lastsession", script + "\n")        // fgets връща и '\n' -> access() пропада
        let db = ResourceDatabase(string: "Dtlogin*altDts: 2\nDtlogin*altDtStart2: /opt/dt2\n")
        let info = makeVerifier(db: db).verify(display: display(sessionType: Notify.lastDt),
                                               greet: GreetInfo(name: "bob"))!
        XCTAssertEqual(info.argv, ["/opt/dt2"])
    }

    func testLastSessionFallbacks() {
        let v = makeVerifier()
        // няма файл и няма ресурси -> session
        XCTAssertEqual(v.verify(display: display(sessionType: Notify.lastDt),
                                greet: GreetInfo(name: "bob"))!.argv, ["/usr/dt/bin/Xsession", "-foo"])
        // файл, но не е изпълним
        let plain = write("plain.txt", "data", mode: 0o644)
        _ = write(".dt/sessions/lastsession", plain)
        XCTAssertEqual(v.verify(display: display(sessionType: Notify.lastDt),
                                greet: GreetInfo(name: "bob"))!.argv, ["/usr/dt/bin/Xsession", "-foo"])
        // празен файл
        _ = write(".dt/sessions/lastsession", "")
        XCTAssertEqual(v.verify(display: display(sessionType: Notify.lastDt),
                                greet: GreetInfo(name: "bob"))!.argv, ["/usr/dt/bin/Xsession", "-foo"])
        // altDts е 0 -> нищо не се намира
        let db = ResourceDatabase(string: "Dtlogin*altDts: 0\nDtlogin*altDtStart1: /x\n")
        XCTAssertEqual(makeVerifier(db: db).verify(display: display(sessionType: Notify.lastDt),
                                                   greet: GreetInfo(name: "bob"))!.argv,
                       ["/usr/dt/bin/Xsession", "-foo"])
    }

    // MARK: среди

    func testUserEnvironmentOrderAndContent() {
        let d = display(sessionType: Notify.dt) {
            $0.environStr = "A=b"
        }
        d.language = "en_US"
        let info = makeVerifier().verify(display: d, greet: GreetInfo(name: "bob"))!
        XCTAssertEqual(info.userEnviron.entries, [
            "LOGNAME=bob", "EXP=1", "DISPLAY=:0", "HOME=\(root)", "USER=bob", "PATH=/u/bin",
            "SHELL=/bin/sh", "TZ=UTC", "LANG=en_US", "A=b", "SESSIONTYPE=dt",
        ])
    }

    func testSystemEnvironment() {
        let d = display()
        d.language = "en_US"
        let info = makeVerifier().verify(display: d, greet: GreetInfo(name: "bob"))!
        XCTAssertEqual(info.systemEnviron.entries, [
            "EXP=1", "TZ=UTC", "DISPLAY=:0", "HOME=\(root)", "USER=bob", "PATH=/s/bin",
            "SHELL=/bin/ksh", "LANG=en_US",
        ])
        // TZ от средата на демона има предимство пред ресурса
        let v = makeVerifier(env: ["TZ": "Europe/Sofia"])
        XCTAssertTrue(v.verify(display: display(), greet: GreetInfo(name: "bob"))!
            .systemEnviron.entries.contains("TZ=Europe/Sofia"))
    }

    func testLanguageFallsBackToCAndRemoteDisplayForcesInternet() {
        let d = display {
            $0.langList = "C de_DE"
        }
        d.language = "xx_XX"
        d.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)
        let info = makeVerifier().verify(display: d, greet: GreetInfo(name: "bob"))!
        XCTAssertTrue(info.userEnviron.entries.contains("LANG=C"))
        XCTAssertTrue(info.userEnviron.entries.contains("XFORCE_INTERNET=True"))
        XCTAssertTrue(info.systemEnviron.entries.contains("XFORCE_INTERNET=True"))
        XCTAssertEqual(d.language, "C")                              // setLang променя езика на дисплея
    }

    func testDtliteAndXdmModeChangeSessionTypeAfterArgvIsChosen() {
        let d = display(sessionType: Notify.ok) { $0.dtlite = true }
        let info = makeVerifier().verify(display: d, greet: GreetInfo(name: "bob"))!
        XCTAssertEqual(d.sessionType, Notify.dtlite)
        XCTAssertTrue(info.userEnviron.entries.contains("SESSIONTYPE=dtlite"))
        XCTAssertEqual(info.argv, ["/usr/dt/bin/Xsession", "-foo"])   // изчислена с оригиналния тип

        let x = display(sessionType: Notify.ok) { $0.xdmMode = true }
        let infoX = makeVerifier().verify(display: x, greet: GreetInfo(name: "bob"))!
        XCTAssertEqual(x.sessionType, Notify.xdm)
        XCTAssertTrue(infoX.userEnviron.entries.contains("SESSIONTYPE=xdm"))

        let none = display(sessionType: Notify.ok)
        XCTAssertFalse(makeVerifier().verify(display: none, greet: GreetInfo(name: "bob"))!
            .userEnviron.entries.contains { $0.hasPrefix("SESSIONTYPE=") })
    }

    func testEmptyPathAndMissingOptionalValuesAreSkipped() {
        let d = display { $0.userPath = nil; $0.systemPath = nil }
        let info = makeVerifier().verify(display: d, greet: GreetInfo(name: "bob"))!
        XCTAssertFalse(info.userEnviron.entries.contains { $0.hasPrefix("PATH=") })
        XCTAssertFalse(info.systemEnviron.entries.contains { $0.hasPrefix("PATH=") })
    }

    func testSystemGroupDatabaseReadsGroups() {
        let all = SystemGroupDatabase().allGroups()
        XCTAssertTrue(all.contains { $0.gid == 0 })
    }
}
