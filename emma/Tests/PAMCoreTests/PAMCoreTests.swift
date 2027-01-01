import CPAM
import Foundation
import XCTest
@testable import PAMCore

/// Модул, който връща зададен отговор и помни какво е питан.
final class FakeModule: PAMModule {
    var results: [PAMOperation: PAMStatus]
    var calls: [PAMOperation] = []
    var body: ((PAMOperation, Int32, PAMTransaction) -> PAMStatus)?

    init(_ results: [PAMOperation: PAMStatus] = [:], body: ((PAMOperation, Int32, PAMTransaction) -> PAMStatus)? = nil) {
        self.results = results
        self.body = body
    }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction, arguments: [String]) -> PAMStatus {
        calls.append(operation)
        return body?(operation, flags, transaction) ?? results[operation] ?? .success
    }
}

class PAMTestCase: XCTestCase {
    var directory = ""

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "pam-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: directory) }

    @discardableResult
    func write(_ name: String, _ text: String) -> String {
        let path = directory + "/" + name
        XCTAssertNoThrow(try text.write(toFile: path, atomically: true, encoding: .utf8))
        return path
    }

    var loader: PAMConfigurationLoader { PAMConfigurationLoader(directories: [directory]) }

    func transaction(_ configuration: String, user: String? = "ivan", modules: [String: PAMModule]? = nil,
                     conversation: PAMConversation? = nil) throws -> PAMTransaction {
        write("test", configuration)
        return try PAMTransaction(service: "test", user: user, loader: loader,
                                  resolver: modules.map(StaticPAMModuleResolver.init), conversation: conversation)
    }
}

final class ConfigurationTests: PAMTestCase {
    private func modules(_ type: PAMModuleType = .auth, _ service: String = "test") throws -> [String] {
        try loader.load(service: service).stacks[type]?.map { "\($0.level)\($0.modulePath)" } ?? []
    }

    func testDebianStyleFile() throws {
        write("common-auth", """
            # comment
            auth\t[success=1 default=ignore]\tpam_unix.so nullok
            auth requisite pam_deny.so
            -session optional pam_systemd.so
            """)
        write("test", "auth required pam_env.so \\\n  envfile=/x [a b=\\]c]\n@include common-auth\n")
        let stacks = try loader.load(service: "TEST").stacks
        XCTAssertEqual(stacks[.auth]?.map(\.modulePath), ["pam_env.so", "pam_unix.so", "pam_deny.so"])
        XCTAssertEqual(stacks[.auth]?[0].arguments, ["envfile=/x", "a b=]c"])
        XCTAssertEqual(stacks[.auth]?[1].control, PAMControl([.success: .jump(1)], default: .ignore))
        XCTAssertEqual(stacks[.session]?.first?.quiet, true)
    }

    func testIncludeTakesOneTypeAndSubstackRaisesLevel() throws {
        write("inner", "auth required a\naccount required b\n")
        write("test", "auth include inner\nauth substack inner\naccount required c\n")
        XCTAssertEqual(try modules(), ["0a", "1a"])
        XCTAssertEqual(try modules(.account), ["0c"])
    }

    func testOtherFillsMissingTypesAndServices() throws {
        write("other", "auth required deny\nsession required s\n")
        write("test", "auth required own\n")
        XCTAssertEqual(try modules(), ["0own"])
        XCTAssertEqual(try modules(.session), ["0s"])
        XCTAssertEqual(try modules(.auth, "unknown"), ["0deny"])
    }

    func testClassicFile() throws {
        let path = write("pam.conf", """
            dtlogin auth required /usr/dt/lib/security/pam_unix.so.2.1
            other   auth required pam_deny.so
            other   session required pam_permit.so
            """)
        let stacks = try PAMConfigurationLoader(directories: [], files: [path]).load(service: "dtlogin").stacks
        XCTAssertEqual(stacks[.auth]?.map(\.modulePath), ["/usr/dt/lib/security/pam_unix.so.2.1"])
        XCTAssertEqual(stacks[.session]?.map(\.modulePath), ["pam_permit.so"])
    }

    func testErrorsStopTheService() {
        for text in ["auth needed x", "what required x", "auth required", "auth [success=maybe] x",
                     "auth [nonsense=ok] x", "auth [success=ok x", "@include missing", "auth include test"] {
            write("test", text + "\n")
            XCTAssertThrowsError(try loader.load(service: "test"), text)
            XCTAssertThrowsError(try PAMTransaction(service: "test", loader: loader), text) {
                XCTAssertEqual($0 as? PAMStatus, .abort)
            }
        }
        XCTAssertThrowsError(try loader.load(service: "../test"))
        XCTAssertThrowsError(try loader.load(service: "none"))
    }

    func testUntrustedFileIsRefused() {
        write("test", "auth required pam_permit.so\n")
        var strict = loader
        strict.requireTrustedOwner = true
        XCTAssertThrowsError(try strict.load(service: "test"))     // /tmp е отворен за всички
    }

    func testModuleNames() {
        XCTAssertEqual(PAMModuleLoader.shortName("/usr/dt/lib/security/pam_unix.so.2.1"), "unix")
        XCTAssertEqual(PAMModuleLoader.shortName("pam_dial_auth.so.1"), "dial_auth")
        XCTAssertNil(PAMModuleLoader.locate("../../etc/passwd"))
    }
}

final class StackTests: PAMTestCase {
    /// Стек от редове "контрол=отговор"; връща крайния статус и кои са викани.
    private func run(_ lines: [(String, PAMStatus)], extra: String = "") throws -> (PAMStatus, [Int]) {
        var modules: [String: PAMModule] = [:]
        var text = ""
        for (index, line) in lines.enumerated() {
            modules["m\(index)"] = FakeModule([.authenticate: line.1])
            text += "auth \(line.0) m\(index)\n"
        }
        let result = try transaction(text + extra, modules: modules).authenticate()
        return (result, lines.indices.filter { !(modules["m\($0)"] as! FakeModule).calls.isEmpty })
    }

    func testClassicControls() throws {
        let fail = PAMStatus.authenticationError, unknown = PAMStatus.userUnknown
        var r = try run([("required", .success), ("required", .success)]); XCTAssertEqual(r.0, .success)
        r = try run([("required", fail), ("required", unknown)]); XCTAssertEqual(r.0, fail); XCTAssertEqual(r.1, [0, 1])
        r = try run([("requisite", fail), ("required", .success)]); XCTAssertEqual(r.0, fail); XCTAssertEqual(r.1, [0])
        r = try run([("sufficient", .success), ("required", fail)]); XCTAssertEqual(r.0, .success); XCTAssertEqual(r.1, [0])
        r = try run([("required", fail), ("sufficient", .success), ("required", .success)])
        XCTAssertEqual(r.0, fail); XCTAssertEqual(r.1, [0, 1, 2])
        r = try run([("sufficient", fail), ("required", .success)]); XCTAssertEqual(r.0, .success)
        r = try run([("optional", fail), ("required", .success)]); XCTAssertEqual(r.0, .success)
        // Никой не е казал "да": отказ.
        r = try run([("optional", fail)]); XCTAssertEqual(r.0, .permissionDenied)
        r = try run([("sufficient", fail)]); XCTAssertEqual(r.0, .permissionDenied)
        r = try run([("required", .ignore)]); XCTAssertEqual(r.0, .permissionDenied)
        r = try run([("required", .newAuthTokenRequired), ("required", .success)]); XCTAssertEqual(r.0, .newAuthTokenRequired)
    }

    func testJumps() throws {
        // Обичайният стек на Debian.
        func debian(_ status: PAMStatus) throws -> (PAMStatus, [Int]) {
            try run([("[success=1 default=ignore]", status), ("requisite", .authenticationError), ("required", .success)])
        }
        var r = try debian(.success); XCTAssertEqual(r.0, .success); XCTAssertEqual(r.1, [0, 2])
        r = try debian(.authenticationError); XCTAssertEqual(r.0, .authenticationError); XCTAssertEqual(r.1, [0, 1])
        // Скок след края е отказ, дори след успех.
        r = try run([("required", .success), ("[success=3 default=bad]", .success)]); XCTAssertEqual(r.0, .permissionDenied)
        r = try run([("[success=bad]", .success)]); XCTAssertEqual(r.0, .permissionDenied)
        r = try run([("required", .authenticationError), ("[success=reset]", .success), ("required", .success)])
        XCTAssertEqual(r.0, .success)
    }

    func testDoneInsideSubstackReturnsToTheParent() throws {
        write("inner", "auth sufficient yes\nauth required no\n")
        let yes = FakeModule(), no = FakeModule([.authenticate: .authenticationError]), last = FakeModule()
        let modules = ["yes": yes, "no": no, "last": last]
        XCTAssertEqual(try transaction("auth substack inner\nauth required last\n", modules: modules).authenticate(), .success)
        XCTAssertEqual(last.calls.count, 1)
        XCTAssertTrue(no.calls.isEmpty)
        XCTAssertEqual(try transaction("auth include inner\nauth required last\n", modules: modules).authenticate(), .success)
        XCTAssertEqual(last.calls.count, 1, "done в include приключва целия стек")
        // Скокът брои substack за един модул.
        XCTAssertEqual(try transaction("auth [success=1 default=bad] yes\nauth substack inner\nauth required last\n",
                                       modules: modules).authenticate(), .success)
        XCTAssertEqual(last.calls.count, 2)
    }

    func testSetcredFollowsTheAuthenticationPath() throws {
        let unix = FakeModule([.authenticate: .success, .setCredentials: .ignore])
        let deny = FakeModule([.authenticate: .authenticationError, .setCredentials: .credentialsError])
        let permit = FakeModule()
        let t = try transaction("auth [success=1 default=ignore] unix\nauth requisite deny\nauth required permit\n",
                                modules: ["unix": unix, "deny": deny, "permit": permit])
        XCTAssertEqual(t.authenticate(), .success)
        XCTAssertEqual(t.setCredentials(), .success)
        XCTAssertTrue(deny.calls.isEmpty)
        XCTAssertEqual(permit.calls, [.authenticate, .setCredentials])
    }

    func testPasswordChangeHasTwoPhases() throws {
        let first = FakeModule(), second = FakeModule([.preliminaryPasswordChange: .tryAgain])
        let t = try transaction("password required first\npassword required second\n", modules: ["first": first, "second": second])
        XCTAssertEqual(t.changeAuthToken(), .tryAgain)
        XCTAssertEqual(first.calls, [.preliminaryPasswordChange])
        second.results = [:]
        XCTAssertEqual(t.changeAuthToken(), .success)
        XCTAssertEqual(first.calls.last, .updatePassword)
    }

    func testMissingModuleAndEmptyStack() throws {
        let t = try transaction("auth required nothing\n", modules: [:])
        XCTAssertEqual(t.authenticate(), .moduleUnknown)
        XCTAssertEqual(t.openSession(), .permissionDenied)
        XCTAssertEqual(try transaction("auth optional nothing\nauth required ok\n", modules: ["ok": FakeModule()]).authenticate(), .success)
    }
}

final class TransactionTests: PAMTestCase {
    func testSecretsAreOnlyForModulesAndForgotten() throws {
        var seen: String?
        let module = FakeModule { _, _, t in seen = try? t.getAuthToken(); return .success }
        let t = try transaction("auth required m\n", modules: ["m": module]) { $0.map { _ in PAMResponse(text: "secret") } }
        XCTAssertEqual(t.authenticate(), .success)
        XCTAssertEqual(seen, "secret")
        XCTAssertNil(t.string(.authToken))
        var pointer: UnsafeRawPointer?
        XCTAssertEqual(c_pam_get_item(t.handle, 6, &pointer), PAMStatus.badItem.rawValue)
    }

    func testEnvironment() throws {
        let t = try transaction("auth required m\n", modules: [:])
        XCTAssertEqual(t.putEnvironment("A=1"), .success)
        XCTAssertEqual(t.putEnvironment("AB=2"), .success)
        XCTAssertEqual(t.putEnvironment("A="), .success)
        XCTAssertEqual(t.environmentList, ["A=", "AB=2"])
        XCTAssertEqual(t.putEnvironment("A"), .success)
        XCTAssertEqual(t.putEnvironment("A"), .badItem)
        XCTAssertEqual(t.putEnvironment("=x"), .badItem)
        XCTAssertEqual(t.environmentList, ["AB=2"])
    }

    func testEndCleansUpOnceInReverseOrder() throws {
        var log: [String] = []
        let module = FakeModule { _, _, t in
            t.setData("a", nil) { _, status in log.append("a1 \(status)") }
            t.setData("b", nil) { _, status in log.append("b \(status)") }
            t.setData("a", nil) { _, status in log.append("a2 \(status)") }
            return .success
        }
        let t = try transaction("auth required m\n", modules: ["m": module])
        t.authenticate()
        t.end(status: .authenticationError)
        t.end()
        XCTAssertEqual(log, ["a1 \(PAMFlags.dataReplace)", "b 7", "a2 7"])
        XCTAssertEqual(t.authenticate(), .systemError)
        XCTAssertEqual(c_pam_authenticate(t.handle, 0), PAMStatus.systemError.rawValue)
    }

    func testModuleCannotRunStacksOnItsOwnTransaction() throws {
        var inner: PAMStatus?
        let module = FakeModule { _, _, t in inner = t.authenticate(); return .success }
        let t = try transaction("auth required m\n", modules: ["m": module])
        XCTAssertEqual(t.authenticate(), .success)
        XCTAssertEqual(inner, .systemError)
    }

    func testBrokenConversations() throws {
        let module = FakeModule { _, _, t in
            do { _ = try t.getAuthToken(); return .success } catch { return error as! PAMStatus }
        }
        for conversation: PAMConversation? in [nil, { _ in nil }, { _ in [] }, { $0.map { _ in PAMResponse() } }] {
            let t = try transaction("auth required m\n", modules: ["m": module], conversation: conversation)
            XCTAssertEqual(t.authenticate(), .conversationError)
        }
    }

    func testFailDelay() throws {
        let module = FakeModule { _, _, t in t.requestDelay(200_000); return .authenticationError }
        let t = try transaction("auth required m\n", modules: ["m": module])
        let start = Date()
        XCTAssertEqual(t.authenticate(), .authenticationError)
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 0.14)
    }

    func testServiceChangeReloadsTheStacks() throws {
        write("second", "auth required pam_deny.so\n")
        let t = try transaction("auth required swift:permit\n")
        XCTAssertEqual(t.authenticate(), .success)
        XCTAssertEqual(t.set(.service, "second"), .success)
        XCTAssertNotEqual(t.authenticate(), .success)
        XCTAssertEqual(t.set(.service, "absent"), .abort)
        XCTAssertEqual(t.service, "second")
    }
}

final class UnixModuleTests: PAMTestCase {
    private let today = 20000
    private var answers: [String] = []
    private var shown: [String] = []

    private func make(shadow: String, arguments: String = "", service: String = "auth") throws -> (PAMTransaction, UnixAccounts) {
        let accounts = UnixAccounts(
            passwdFile: write("passwd", "ivan:x:1000:1000::/home/ivan:/bin/sh\nopen::1001:1001::/:/bin/sh\n"),
            shadowFile: write("shadow", "root:*:1:0:99999:7:::\n\(shadow)\nlast:!:1::::::\n"))
        let text = PAMModuleType.allCases.map { "\($0.rawValue) required unix \(arguments)\n" }.joined()
        let t = try transaction(text, modules: ["unix": UnixModule(accounts: accounts, today: today)]) { [unowned self] messages in
            messages.map { message in
                if message.style > 2 { self.shown.append(message.text); return PAMResponse() }
                return PAMResponse(text: self.answers.isEmpty ? "" : self.answers.removeFirst())
            }
        }
        return (t, accounts)
    }

    private lazy var hash = PasswordHash.make("pa55word")!

    func testPassword() throws {
        let (t, _) = try make(shadow: "ivan:\(hash):19990:0:99999:7:::", arguments: "nodelay")
        answers = ["pa55word"]
        XCTAssertEqual(t.authenticate(), .success)
        answers = ["wrong"]
        XCTAssertEqual(t.authenticate(), .authenticationError)
        t.set(.user, "nobody-here")
        answers = ["pa55word"]
        XCTAssertEqual(t.authenticate(), .userUnknown)
        let (locked, _) = try make(shadow: "ivan:!\(hash):19990:0:99999:7:::", arguments: "nodelay")
        answers = ["pa55word"]
        XCTAssertEqual(locked.authenticate(), .authenticationError)
    }

    func testEmptyPasswordNeedsNullok() throws {
        var (t, _) = try make(shadow: "", arguments: "nodelay")
        t.set(.user, "open")
        XCTAssertEqual(t.authenticate(), .authenticationError)
        (t, _) = try make(shadow: "", arguments: "nodelay nullok")
        t.set(.user, "open")
        XCTAssertEqual(t.authenticate(), .success)
        XCTAssertEqual(t.authenticate(flags: PAMFlags.disallowNullAuthToken), .authenticationError)
    }

    func testAging() throws {
        let cases: [(String, PAMStatus, Int)] = [
            ("19990:0:99999:7:::", .success, 0), ("0:0:99999:7:::", .newAuthTokenRequired, 1),
            ("19990:0:99999:7::20000:", .accountExpired, 1), ("19990:0:99999:7::20001:", .success, 0),
            ("19900:0:90:7:::", .newAuthTokenRequired, 1), ("19900:0:90:7:5::", .authTokenExpired, 1),
            ("19900:0:105:7:::", .success, 1), (":::::::", .success, 0),
        ]
        for (fields, expected, messages) in cases {
            shown = []
            XCTAssertEqual(try make(shadow: "ivan:\(hash):\(fields)").0.accountManagement(), expected, fields)
            XCTAssertEqual(shown.count, messages, fields)
        }
    }

    func testExpiredPasswordIsChanged() throws {
        let (t, accounts) = try make(shadow: "ivan:\(hash):0:0:99999:7:::", arguments: "nodelay")
        chmod(accounts.shadowFile, 0o640)
        answers = ["pa55word", "different1", "different1"]
        XCTAssertEqual(t.changeAuthToken(flags: PAMFlags.changeExpiredAuthToken), .success)
        XCTAssertEqual(accounts.find("ivan")?.aging?.lastChange, today)
        XCTAssertTrue(PasswordHash.matches("different1", hash: accounts.find("ivan")?.hash ?? ""))
        let text = try String(contentsOfFile: accounts.shadowFile, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("root:*:1:0:99999:7:::\nivan:"))
        XCTAssertTrue(text.hasSuffix(":20000:0:99999:7:::\nlast:!:1::::::\n"))
        var info = stat()
        XCTAssertEqual(stat(accounts.shadowFile, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o640)
    }

    func testRejectedPasswordChanges() throws {
        let flag = PAMFlags.changeExpiredAuthToken
        let cases: [([String], PAMStatus)] = [
            (["wrong"], .authenticationError), (["pa55word", "different1", "other"], .tryAgain),
            (["pa55word", "pa55word", "pa55word"], .authTokenError), (["pa55word", "abc", "abc"], .authTokenError),
            (["pa55word", "xIVANx99", "xIVANx99"], .authTokenError),
        ]
        for (given, expected) in cases {
            let (t, accounts) = try make(shadow: "ivan:\(hash):0:0:99999:7:::", arguments: "nodelay")
            answers = given
            XCTAssertEqual(t.changeAuthToken(flags: flag), expected, "\(given)")
            XCTAssertEqual(accounts.find("ivan")?.aging?.lastChange, 0)
        }
    }
}

final class MasterPasswdTests: PAMTestCase {
    /// Seconds of master.passwd against the rules for shadow days.
    func testDates() {
        let day = 86_400, now = 20_000 * day + 3_600
        func aging(_ change: Int) -> UnixAccount.Aging {
            var last = 0, maximum = 0
            cpam_password_dates(Int64(change), Int64(now), &last, &maximum)
            return .init(lastChange: last, maximum: maximum)
        }
        XCTAssertFalse(UnixModule.isExpired(aging(0), 20_000))
        XCTAssertTrue(UnixModule.isExpired(aging(-1), 20_000))
        XCTAssertTrue(UnixModule.isExpired(aging(now - 1), 20_000))
        XCTAssertFalse(UnixModule.isExpired(aging(now + 1), 20_000))
        XCTAssertFalse(UnixModule.isExpired(aging(now + 5 * day), 20_000))
        let later = aging(now + 5 * day)
        XCTAssertEqual(later.lastChange + later.maximum - 20_000, 5)
        XCTAssertEqual(cpam_expiry_day(0, Int64(now)), -1)
        XCTAssertLessThanOrEqual(cpam_expiry_day(Int64(now - 1), Int64(now)), 20_000)
        XCTAssertEqual(cpam_expiry_day(Int64(now + 60), Int64(now)), 20_001)
    }

    func testStoresWithPW() throws {
        let output = write("pw.out", "")
        let program = write("pw", "#!/bin/sh\necho \"$@\" > \(output)\ncat >> \(output)\n[ \"$3\" = ivan ]\n")
        chmod(program, 0o755)
        XCTAssertEqual(UnixAccounts.system.storeWithPW(hash: "$6$salt$hash", for: "ivan", mustChangeAt: 0, program: program), .success)
        XCTAssertEqual(try String(contentsOfFile: output, encoding: .utf8), "usermod -n ivan -H 0 -p 0\n$6$salt$hash\n")
        XCTAssertEqual(UnixAccounts.system.storeWithPW(hash: "x", for: "nobody", mustChangeAt: 0, program: program), .authTokenError)
        XCTAssertEqual(UnixAccounts.system.storeWithPW(hash: "x", for: "ivan", mustChangeAt: 0, program: "/nonexistent"), .authTokenError)
    }
}

final class OtherModuleTests: PAMTestCase {
    func testDialupPasswordFollowsTheShell() {
        let text = "/bin/ksh:AAA:\n/usr/bin/sh:BBB:\n"
        XCTAssertEqual(DialAuthModule.password(forShell: "/bin/ksh", in: text), "AAA")
        XCTAssertEqual(DialAuthModule.password(forShell: "/bin/bash", in: text), "BBB")
        XCTAssertNil(DialAuthModule.password(forShell: "/bin/bash", in: nil))
    }

    func testDialupAsksOnlyOnListedLines() throws {
        let hash = PasswordHash.make("line")!
        let module = DialAuthModule(lines: write("dialups", "/dev/ttyS0\n"),
                                    passwords: write("d_passwd", "/usr/bin/sh:\(hash):\n"))
        var answer = "wrong", asked = 0
        let user = String(cString: getpwuid(getuid())!.pointee.pw_name)
        let t = try transaction("auth required d\n", user: user, modules: ["d": module]) {
            asked += 1
            return $0.map { _ in PAMResponse(text: answer) }
        }
        t.set(.tty, "/dev/tty1")
        XCTAssertEqual(t.authenticate(), .success)
        XCTAssertEqual(asked, 0)
        t.set(.tty, "/dev/ttyS0")
        XCTAssertEqual(t.authenticate(), .authenticationError)
        answer = "line"
        XCTAssertEqual(t.authenticate(), .success)
    }

    func testNologin() throws {
        let path = write("nologin", "Back at 5.\n")
        var shown: [String] = []
        let user = String(cString: getpwuid(getuid())!.pointee.pw_name)
        let t = try transaction("account required swift:nologin file=\(path)\naccount required swift:permit\n", user: user) {
            shown += $0.map(\.text)
            return $0.map { _ in PAMResponse() }
        }
        XCTAssertEqual(t.accountManagement(), getuid() == 0 ? .success : .authenticationError)
        if getuid() != 0 { XCTAssertEqual(shown, ["Back at 5."]) }
        unlink(path)
        XCTAssertEqual(t.accountManagement(), .success)
    }
}
