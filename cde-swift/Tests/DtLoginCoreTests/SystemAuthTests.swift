import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

private struct FakeUsers: UserDatabase {
    var users: [String: PasswdEntry] = [:]
    var shadow: [String: String] = [:]
    func passwd(named name: String) -> PasswdEntry? { users[name] }
    func shadowHash(named name: String) -> String? { shadow[name] }
}

private struct FakeHasher: PasswordHasher {
    /// като crypt(): връща хеша (солта), ако паролата е вярна
    var correct = "secret"
    var returnsNil = false
    func crypt(_ password: String, salt: String) -> String? {
        if returnsNil { return nil }
        return password == correct ? salt : "wrong-hash"
    }
}

private final class FakeCredentials: ProcessCredentials {
    var log: [String] = []
    var failing: Set<String> = []
    func changeDirectory(_ path: String) -> Bool { log.append("chdir \(path)"); return !failing.contains("chdir") }
    func setGroup(_ gid: gid_t) -> Bool { log.append("setgid \(gid)"); return !failing.contains("setgid") }
    func setEffectiveUser(_ uid: uid_t) -> Bool { log.append("seteuid \(uid)"); return !failing.contains("seteuid \(uid)") }
    func setUser(_ uid: uid_t) -> Bool { log.append("setuid \(uid)"); return !failing.contains("setuid") }
    func initGroups(user: String, gid: gid_t) -> Bool {
        log.append("initgroups \(user) \(gid)"); return !failing.contains("initgroups")
    }
}

final class SystemAuthTests: XCTestCase {
    private let bob = PasswdEntry(name: "bob", passwd: "x", uid: 1000, gid: 100,
                                  dir: "/home/bob", shell: "/bin/sh")

    private func makeDisplay() -> ManagedDisplay {
        DisplayList(logger: Logger()).new(name: ":0", displayClass: nil)!
    }

    private func make(_ hasher: FakeHasher = FakeHasher(), shadow: Bool = true)
        -> (ShadowAuthenticator, FakeCredentials)
    {
        var users = FakeUsers(users: ["bob": bob, "alice": PasswdEntry(name: "alice", passwd: "A-HASH",
                                      uid: 1001, gid: 101, dir: "/home/alice", shell: "/bin/sh")])
        if shadow { users.shadow["bob"] = "B-HASH" }
        let creds = FakeCredentials()
        return (ShadowAuthenticator(users: users, hasher: hasher, credentials: creds, logger: Logger()), creds)
    }

    func testSuccessRunsTheOriginalCredentialSequence() {
        let (auth, creds) = make()
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "bob", password: "secret"), .ok)
        XCTAssertEqual(creds.log, ["chdir /home/bob", "setgid 100", "seteuid 1000", "seteuid 0"])
    }

    func testShadowHashReplacesPasswdFieldAndPasswdFieldIsUsedWithoutShadow() {
        // със shadow: солта е B-HASH; без shadow за alice: A-HASH
        let (auth, _) = make()
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "alice", password: "secret"), .ok)
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "bob", password: "secret"), .ok)
    }

    func testWrongPasswordAndChallenge() {
        let (auth, creds) = make()
        let d = makeDisplay()
        XCTAssertEqual(auth.authenticate(display: d, name: "bob", password: "nope"), .invalid)
        XCTAssertEqual(auth.authenticate(display: d, name: "bob", password: nil), .challenge)   // без парола: CHALLENGE
        XCTAssertEqual(auth.authenticate(display: d, name: "ghost", password: "x"), .invalid)
        XCTAssertEqual(creds.log, ["seteuid 0"])           // 3-тият неуспех вика Audit
    }

    func testNilAndEmptyName() {
        let (auth, _) = make()
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: nil, password: "secret"), .invalid)
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "", password: "secret"), .invalid)
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "", password: nil), .challenge)
    }

    func testAuditEveryThirdFailureOnly() {
        let (auth, creds) = make()
        let d = makeDisplay()
        for _ in 0..<2 { _ = auth.authenticate(display: d, name: "bob", password: "bad") }
        XCTAssertEqual(creds.log, [])
        _ = auth.authenticate(display: d, name: "bob", password: "bad")
        XCTAssertEqual(creds.log, ["seteuid 0"])
        for _ in 0..<3 { _ = auth.authenticate(display: d, name: "bob", password: "bad") }
        XCTAssertEqual(creds.log, ["seteuid 0", "seteuid 0"])
        // 6 неуспеха досега. Успехът не нулира брояча (както в C): 7-ми и 8-ми неуспех
        // не викат Audit, 9-ят го вика.
        creds.log = []
        _ = auth.authenticate(display: d, name: "bob", password: "bad")     // 7
        _ = auth.authenticate(display: d, name: "bob", password: "bad")     // 8
        XCTAssertEqual(creds.log, [])
        _ = auth.authenticate(display: d, name: "bob", password: "bad")     // 9
        XCTAssertEqual(creds.log, ["seteuid 0"])
    }

    func testHomeGidAndUidFailures() {
        var (auth, creds) = make()
        creds.failing = ["chdir"]
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "bob", password: "secret"), .home)
        XCTAssertEqual(creds.log, ["chdir /home/bob", "seteuid 0"])

        (auth, creds) = make()
        creds.failing = ["setgid"]
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "bob", password: "secret"), .badGID)
        XCTAssertEqual(creds.log, ["chdir /home/bob", "setgid 100", "seteuid 0"])

        (auth, creds) = make()
        creds.failing = ["seteuid 1000"]
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "bob", password: "secret"), .badUID)
        XCTAssertEqual(creds.log, ["chdir /home/bob", "setgid 100", "seteuid 1000", "seteuid 0"])
    }

    func testCryptReturningNilIsAMismatch() {
        let (auth, _) = make(FakeHasher(correct: "secret", returnsNil: true))
        XCTAssertEqual(auth.authenticate(display: makeDisplay(), name: "bob", password: "secret"), .invalid)
    }

    func testVFValuesMatchSysauthH() {
        XCTAssertEqual(LoginResult.ok.rawValue, 1)
        XCTAssertEqual(LoginResult.passwdAged.rawValue, 5)
        XCTAssertEqual(LoginResult.noLogin.rawValue, 10)
        XCTAssertEqual(LoginResult.challenge.rawValue, 12)
        XCTAssertEqual(LoginResult.message.rawValue, 13)
    }

    func testSystemUserDatabaseFindsRoot() {
        let root = SystemUserDatabase().passwd(named: "root")
        XCTAssertEqual(root?.uid, 0)
        XCTAssertNil(SystemUserDatabase().passwd(named: "no-such-user-dtlogin"))
    }
}
