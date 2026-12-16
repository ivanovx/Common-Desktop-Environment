import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

private final class FakeHandle: PamHandle {
    var items: [(PamItem, String)] = []
    var authStatus: Int32 = 0
    var setCredStatus: Int32 = 0
    var calls: [String] = []
    var endedWith: Int32?
    func setItem(_ item: PamItem, _ value: String) -> Int32 { items.append((item, value)); return 0 }
    func authenticate(flags: Int32) -> Int32 { calls.append("auth"); return authStatus }
    func setCred(establish: Bool) -> Int32 { calls.append("setcred"); return setCredStatus }
    func openSession(flags: Int32) -> Int32 { calls.append("open"); return 0 }
    func closeSession(flags: Int32) -> Int32 { calls.append("close"); return 0 }
    func end(status: Int32) { endedWith = status; calls.append("end") }
}

private final class FakeLibrary: PamLibrary {
    let handle = FakeHandle()
    var startStatus: Int32 = 0
    var starts = 0
    var service: String?
    var user: String??
    var conversation: PamConversation?
    func start(service: String, user: String?, conversation: @escaping PamConversation)
        -> (status: Int32, handle: PamHandle?)
    {
        starts += 1
        self.service = service
        self.user = .some(user)
        self.conversation = conversation
        return (startStatus, startStatus == 0 ? handle : nil)
    }
}

private final class FakeCreds: ProcessCredentials {
    var log: [String] = []
    var failing: Set<String> = []
    func changeDirectory(_ path: String) -> Bool { true }
    func setGroup(_ gid: gid_t) -> Bool { log.append("setgid \(gid)"); return !failing.contains("setgid") }
    func setEffectiveUser(_ uid: uid_t) -> Bool { true }
    func setUser(_ uid: uid_t) -> Bool { log.append("setuid \(uid)"); return !failing.contains("setuid") }
    func initGroups(user: String, gid: gid_t) -> Bool {
        log.append("initgroups \(user) \(gid)"); return !failing.contains("initgroups")
    }
}

private final class FakeUtmp: UtmpManagement {
    var log: [String] = []
    func setUtmp(user: String?, tty: String, host: String?, sessionType: Int, entryType: Int,
                 entryID: [UInt8]) -> Int32 {
        log.append("set \(tty) session=\(sessionType) entry=\(entryType)"); return 0
    }
    func resetUtmp(user: String?, tty: String, host: String?, entryType: Int, entryID: [UInt8]) -> Int32 {
        log.append("reset \(tty) entry=\(entryType)"); return 0
    }
}

final class PamServiceTests: XCTestCase {
    private func make() -> (PamService, FakeLibrary, FakeCreds, FakeUtmp, () -> [Int]) {
        let lib = FakeLibrary()
        let creds = FakeCreds()
        let utmp = FakeUtmp()
        var sleeps: [Int] = []
        let svc = PamService(library: lib, credentials: creds, utmp: utmp, logger: Logger())
        svc.sleeper = { sleeps.append($0) }
        return (svc, lib, creds, utmp, { sleeps })
    }

    func testSuccessKeepsHandleAndReusesIt() {
        let (svc, lib, _, _, sleeps) = make()
        XCTAssertEqual(svc.authenticate(prog: "dtlogin", display: "h:0", password: "pw", user: "bob",
                                        line: "tty1"), PamStatus.success)
        XCTAssertEqual(lib.service, "dtlogin")
        XCTAssertEqual(lib.handle.items.map { "\($0.0)=\($0.1)" }, ["tty=/dev/tty1", "rhost=h:0"])
        XCTAssertEqual(sleeps(), [])
        XCTAssertNil(lib.handle.endedWith)

        let conv = lib.conversation!
        XCTAssertEqual(conv([PamMessage(style: 1, text: "Password:")]).responses, ["pw"])

        XCTAssertEqual(svc.authenticate(prog: "dtlogin", display: "h:0", password: "pw", user: "bob",
                                        line: "tty1"), PamStatus.success)
        XCTAssertEqual(lib.starts, 1)                                  // същият handle
        XCTAssertTrue(lib.handle.items.contains { $0.0 == .service && $0.1 == "dtlogin" })
        XCTAssertTrue(lib.handle.items.contains { $0.0 == .user && $0.1 == "bob" })
    }

    func testNilPasswordIsAuthErrWithoutStartingPam() {
        let (svc, lib, _, _, _) = make()
        XCTAssertEqual(svc.authenticate(prog: "dtlogin", display: "h:0", password: nil, user: "bob",
                                        line: "tty1"), PamStatus.authErr)
        XCTAssertEqual(lib.starts, 0)
    }

    func testMissingLineBecomesDevNULL() {
        let (svc, lib, _, _, _) = make()
        _ = svc.authenticate(prog: "dtlogin", display: "h:0", password: "", user: "bob", line: nil)
        XCTAssertEqual(lib.handle.items.first.map { $0.1 }, "/dev/NULL")
    }

    func testFailureSleepsEndsHandleAndPenaltyAfterFiveTries() {
        let (svc, lib, _, _, sleeps) = make()
        lib.handle.authStatus = PamStatus.authErr
        for _ in 0..<5 {
            XCTAssertEqual(svc.authenticate(prog: "dtlogin", display: "h:0", password: "bad",
                                            user: "bob", line: "tty1"), PamStatus.authErr)
        }
        XCTAssertEqual(sleeps(), [4, 4, 4, 4, 4])
        XCTAssertEqual(lib.handle.endedWith, PamStatus.abort)
        XCTAssertEqual(lib.starts, 5)                                  // handle се създава наново

        _ = svc.authenticate(prog: "dtlogin", display: "h:0", password: "bad", user: "bob", line: "tty1")
        XCTAssertEqual(Array(sleeps().suffix(2)), [4, 20])                    // 6-ият опит: още 20 секунди
    }

    func testStartFailureIsReturned() {
        let (svc, lib, _, _, sleeps) = make()
        lib.startStatus = PamStatus.authErr
        XCTAssertEqual(svc.authenticate(prog: "dtlogin", display: "h:0", password: "pw", user: "bob",
                                        line: "tty1"), PamStatus.authErr)
        XCTAssertEqual(sleeps(), [])
    }

    // MARK: login_conv

    func testConversationQuirks() {
        let (svc, lib, _, _, _) = make()
        let before = svc.loginConv([PamMessage(style: 1, text: nil)])
        XCTAssertEqual(before.responses, [nil])                        // още няма парола

        _ = svc.authenticate(prog: "dtlogin", display: "h:0", password: "pw", user: "bob", line: "tty1")
        let mixed = lib.conversation!([PamMessage(style: 1, text: nil), PamMessage(style: 3, text: "e"),
                                       PamMessage(style: 4, text: "i")])
        XCTAssertEqual(mixed.status, PamStatus.success)
        XCTAssertEqual(mixed.responses, ["pw", nil, nil])

        // непознат вид (ECHO_ON) не придвижва указателя: всичко се чете като първото съобщение
        let unknownFirst = lib.conversation!([PamMessage(style: 2, text: "login:"),
                                              PamMessage(style: 1, text: "Password:")])
        XCTAssertEqual(unknownFirst.responses, [nil, nil])

        XCTAssertEqual(lib.conversation!([]).status, PamStatus.convErr)
    }

    // MARK: PamSetCred

    func testSetCredentialsSequence() {
        let (svc, lib, creds, _, _) = make()
        XCTAssertEqual(svc.setCredentials(prog: "dtlogin", user: "bob", uid: 1000, gid: 100), PamStatus.success)
        XCTAssertEqual(creds.log, ["setgid 100", "initgroups bob 100", "setuid 1000"])
        XCTAssertEqual(lib.handle.calls, ["setcred"])
    }

    func testSetCredentialsFailures() {
        var (svc, lib, creds, _, _) = make()
        XCTAssertEqual(svc.setCredentials(prog: "dtlogin", user: nil, uid: 1000, gid: 100),
                       PamStatus.initGroupFail)
        XCTAssertEqual(creds.log, ["setgid 100"])

        (svc, lib, creds, _, _) = make()
        creds.failing = ["setgid"]
        // особеност на C: initgroups се вика и след неуспешен setgid, статусът остава BAD_GID
        XCTAssertEqual(svc.setCredentials(prog: "dtlogin", user: "bob", uid: 1000, gid: 100), PamStatus.badGID)
        XCTAssertEqual(creds.log, ["setgid 100", "initgroups bob 100"])
        XCTAssertEqual(lib.handle.calls, [])

        (svc, lib, creds, _, _) = make()
        creds.failing = ["initgroups"]
        XCTAssertEqual(svc.setCredentials(prog: "dtlogin", user: "bob", uid: 1000, gid: 100),
                       PamStatus.initGroupFail)

        (svc, lib, creds, _, _) = make()
        lib.handle.setCredStatus = PamStatus.authErr
        XCTAssertEqual(svc.setCredentials(prog: "dtlogin", user: "bob", uid: 1000, gid: 100), PamStatus.authErr)
        XCTAssertFalse(creds.log.contains("setuid 1000"))

        (svc, lib, creds, _, _) = make()
        creds.failing = ["setuid"]
        XCTAssertEqual(svc.setCredentials(prog: "dtlogin", user: "bob", uid: 1000, gid: 100), PamStatus.badUID)
    }

    // MARK: PamAccounting

    func testAccountingByEntryType() {
        var (svc, lib, _, utmp, _) = make()
        _ = svc.accounting(prog: "dtlogin", display: "h:0", entryID: [1, 2, 3, 4], user: "bob",
                           line: "tty1", pid: 7, entryType: UtmpEntryType.userProcess, exitCode: 0)
        XCTAssertEqual(lib.handle.calls, ["open"])
        XCTAssertEqual(utmp.log, ["set /dev/tty1 session=4 entry=7"])

        (svc, lib, _, utmp, _) = make()
        _ = svc.accounting(prog: "dtlogin", display: "h:0", entryID: [1, 2, 3, 4], user: "bob",
                           line: "tty1", pid: 7, entryType: UtmpEntryType.accounting, exitCode: 0)
        XCTAssertEqual(lib.handle.calls, ["open", "close"])               // ACCOUNTING пада в DEAD_PROCESS
        XCTAssertEqual(utmp.log, ["set tty1 session=2 entry=8", "reset tty1 entry=8"])

        (svc, lib, _, utmp, _) = make()
        _ = svc.accounting(prog: "dtlogin", display: "h:0", entryID: [], user: "bob", line: "tty1",
                           pid: 7, entryType: UtmpEntryType.deadProcess, exitCode: 0)
        XCTAssertEqual(lib.handle.calls, ["close"])
        XCTAssertEqual(utmp.log, ["reset /dev/tty1 entry=8"])

        (svc, lib, _, utmp, _) = make()
        _ = svc.accounting(prog: "dtlogin", display: "h:0", entryID: [], user: "bob", line: "tty1",
                           pid: 7, entryType: UtmpEntryType.loginProcess, exitCode: 0)
        XCTAssertEqual(lib.handle.calls, ["open"])
        XCTAssertEqual(utmp.log, ["set /dev/tty1 session=0 entry=6"])
    }

    // MARK: sysauth.c, PAM клон

    private func display(foreign: Bool = false, getty: String? = "tty1") -> ManagedDisplay {
        let d = DisplayList(logger: Logger()).new(name: ":0", displayClass: nil)!
        d.gettyLine = getty
        if foreign { d.displayType = DisplayType(location: .foreign) }
        return d
    }

    func testPamAuthenticatorMapsStatuses() {
        let (svc, lib, _, _, _) = make()
        let auth = PamAuthenticator(pam: svc)

        XCTAssertEqual(auth.authenticate(display: display(), name: "bob", password: "pw"), .ok)
        XCTAssertEqual(auth.authenticate(display: display(), name: nil, password: "pw"), .invalid)
        XCTAssertEqual(auth.authenticate(display: display(), name: "bob", password: nil), .challenge)

        lib.handle.authStatus = PamStatus.newAuthTokReqd
        XCTAssertEqual(auth.authenticate(display: display(), name: "bob", password: "pw"), .passwdAged)
        lib.handle.authStatus = PamStatus.authErr
        XCTAssertEqual(auth.authenticate(display: display(), name: "bob", password: "pw"), .invalid)
    }

    func testPamAuthenticatorUsesNetworkDeviceForRemoteDisplays() {
        let (svc, lib, _, _, _) = make()
        let auth = PamAuthenticator(pam: svc, networkDevice: "/dev/dtremote")
        _ = auth.authenticate(display: display(foreign: true, getty: nil), name: "bob", password: "pw")
        XCTAssertEqual(lib.handle.items.first.map { $0.1 }, "/dev/dtremote")

        let (svc2, lib2, _, _, _) = make()
        let local = PamAuthenticator(pam: svc2, networkDevice: "/dev/dtremote")
        _ = local.authenticate(display: display(), name: "bob", password: "pw")
        XCTAssertEqual(lib2.handle.items.first.map { $0.1 }, "/dev/tty1")
    }
}
