import PAMCore
import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

/// Процесът за дисплея от край до край, с истински тръби и процеси: екранът за
/// вход е скрипт на Python, а сесията е shell скрипт.
final class SessionTests: XCTestCase {
    private var root = ""
    private let logger = Logger(config: LogConfig(errorLogFile: nil))

    private struct NoConnector: XConnector { func open(displayName: String) -> XConnection? { nil } }

    private struct OneUser: UserDatabase {
        let home: String
        func passwd(named name: String) -> PasswdEntry? {
            name == "niels" ? PasswdEntry(name: name, passwd: "x", uid: getuid(), gid: getgid(), dir: home, shell: "/bin/sh") : nil
        }
        func shadowHash(named name: String) -> String? { nil }
    }

    private final class FakeSession: LoginSession {
        let userName: String
        let record: (String) -> Void
        init(_ name: String, _ record: @escaping (String) -> Void) { userName = name; self.record = record }
        func open(identity: ProcessIdentity, environment: [String]) -> [String]? {
            record("open")
            return environment + ["FROM_PAM=yes", "PATH=/usr/bin:/bin"]
        }
        func close() { record("close") }
    }

    private struct FakeAuthenticator: LoginAuthenticator {
        let record: (String) -> Void
        func login(display: ManagedDisplay, name: String, prompter: LoginPrompter) -> LoginAttempt {
            guard let password = prompter.ask("Password: ", echo: false) else { return .cancelled }
            record("\(name)/\(password)")
            return password == "secret" ? .success(FakeSession(name, record)) : .failure("Login incorrect")
        }
    }

    override func setUp() {
        var template = Array("/tmp/dtlogin-session-XXXXXX".utf8CString)
        root = String(cString: mkdtemp(&template)!)
        for directory in ["home", "home/.dt", "home/.dt/sessions", "var"] { mkdir("\(root)/\(directory)", 0o755) }
        SignalPipe.install([SIGCHLD, SIGTERM])
    }

    override func tearDown() {
        for number in [SIGCHLD, SIGTERM] { signal(number, SIG_DFL) }
        _ = ProcessLauncher(argv: ["/bin/rm", "-rf", root], environment: ProcessEnvironment()).run()
    }

    private func script(_ name: String, _ text: String, shell: String = "/bin/sh") -> String {
        let path = "\(root)/\(name)"
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o755)
        writeAll(fd: fd, "#!\(shell)\n\(text)\n")
        close(fd)
        return path
    }

    private func text(_ name: String) -> String {
        readFileBytes("\(root)/\(name)").map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Пакетите на FreeBSD дават `python3.11`, а `python3` е отделен пакет.
    private static let python: String? = {
        let names = ["python3"] + (8...20).reversed().map { "python3.\($0)" }
        for folder in ["/usr/bin/", "/usr/local/bin/"] {
            for name in names where access(folder + name, X_OK) == 0 { return folder + name }
        }
        return nil
    }()

    /// Екран, който изпълнява `body`; `ask()` връща (код, номер, текст).
    private func greeter(_ body: String) throws -> String {
        guard let python = Self.python else { throw XCTSkip("няма Python 3") }
        return script("greeter", """
        import os, struct, sys
        if '-export-background' in sys.argv:
            os.write(1, b'tile #102030\\nPICTURE'); sys.exit(0)
        def ask():
            head = os.read(0, 4)
            op, _, size = struct.unpack('=BBH', head)
            data = head + (os.read(0, size - 4) if size > 4 else b'')
            if op == 5:
                number, offset = struct.unpack('=HH', data[8:12])
            elif op == 3:
                number, offset = struct.unpack('=HH', data[4:8])
            else:
                return op, 0, ''
            return op, number, data[offset:].split(b'\\0')[0].decode()
        def reply(op, text=None):
            body = b'' if text is None else struct.pack('=H', 6) + text.encode() + b'\\0'
            os.write(1, struct.pack('=BBH', op, 0, 4 + len(body)) + body)
        \(body)
        """, shell: python)
    }

    private func controller(greeter: String, session: String = "", startup: String? = nil, reset: String? = nil,
                            record: @escaping (String) -> Void) -> (SessionController, ManagedDisplay) {
        let loader = ResourceLoader(argv: ["dtlogin"], logger: logger)
        loader.defaults.paths.configurationTop = root
        loader.defaults.paths.installationTop = root
        loader.defaults.paths.logfilesTop = "\(root)/var"
        loader.reinit()
        loader.loadDMResources()
        let d = ManagedDisplay(name: ":7", displayClass: nil)!
        var r = loader.loadDisplayResources(displayName: ":7", displayClass: nil)
        r.greeter = greeter
        r.session = session
        r.startup = startup
        r.reset = reset
        r.failsafeClient = "/usr/bin/false"
        r.resetSignal = 0
        r.language = "C"
        d.resources = r
        let server = XServerManager(connector: NoConnector(), pseudoUser: PseudoUser(uid: 0, gid: 0), logger: logger)
        let controller = SessionController(loader: loader, xserver: server, access: AccessControl(accessFile: nil),
                                           languageList: "C", logger: logger)
        controller.users = OneUser(home: "\(root)/home")
        controller.authenticator = FakeAuthenticator(record: record)
        controller.dropsPrivileges = false
        controller.failureDelay = 0
        controller.killDelay = 1
        return (controller, d)
    }

    func testWrongThenRightPasswordRunsTheSession() throws {
        var events: [String] = []
        let program = try greeter("""
        assert ask() == (5, 1, 'Login:'); reply(5, 'niels')
        assert ask() == (5, 2, 'Password: '); reply(5, 'wrong')
        assert ask() == (3, 0, 'Login incorrect'); reply(3)
        assert ask()[1] == 1; reply(5, 'niels')
        assert ask()[1] == 2; reply(5, 'secret')
        assert ask()[0] == 2; reply(2); sys.exit(9)
        """)
        let session = script("session", "echo \"$USER $FROM_PAM $SESSIONTYPE $XDG_SESSION_TYPE $PWD\" > \(root)/ran")
        let startup = script("startup", "echo \"$1 $ITE\" > \(root)/started")
        let reset = script("reset", "echo \"$USER\" > \(root)/reset-ran")
        let (controller, d) = controller(greeter: program, session: session, startup: startup, reset: reset) { events.append($0) }
        d.gettyLine = "tty7"

        XCTAssertEqual(controller.manageSession(d), DisplayExit.obeySession)
        XCTAssertEqual(events, ["niels/wrong", "niels/secret", "open", "close"])
        XCTAssertEqual(text("ran"), "niels yes dt x11 \(root)/home\n")
        XCTAssertEqual(text("started"), "\(session) tty7\n")
        XCTAssertEqual(text("reset-ran"), "niels\n")
        XCTAssertEqual(text("home/.dt/sessions/lastsession"), session)
        XCTAssertEqual(text("var/greeter/background"), "PICTURE")
        XCTAssertEqual(text("var/greeter/background.conf"), "tile #102030\n")
    }

    /// Restart и Shut Down от менюто: сесията свършва с уговорен код.
    func testSessionTurnsTheMachineOff() throws {
        for (allowed, code) in [(true, DisplayExit.shutdown), (false, DisplayExit.obeySession)] {
            let program = try greeter("""
            ask(); reply(5, 'niels'); ask(); reply(5, 'secret')
            assert ask()[0] == 2; reply(2); sys.exit(9)
            """)
            let session = script("session", "echo \"power=$DTLOGIN_POWER\" > \(root)/ran; exit 86")
            let (controller, d) = controller(greeter: program, session: session) { _ in }
            d.resources.allowShutdown = allowed
            XCTAssertEqual(controller.manageSession(d), code)
            XCTAssertEqual(text("ran"), allowed ? "power=1\n" : "power=\n")
        }
    }

    func testClearStartsOverWithoutAMessage() throws {
        var events: [String] = []
        let program = try greeter("""
        ask(); reply(5, 'niels'); ask(); reply(9)
        assert ask() == (5, 1, 'Login:')
        sys.exit(2)
        """)
        let (controller, d) = controller(greeter: program) { events.append($0) }
        XCTAssertEqual(controller.manageSession(d), DisplayExit.reserver)
        XCTAssertEqual(events, [])
    }

    /// Изходният код на екрана сам по себе си не пуска никого.
    func testSessionCodeWithoutAuthenticationIsRefused() throws {
        var events: [String] = []
        let session = script("session", "touch \(root)/ran")
        let (controller, d) = controller(greeter: try greeter("ask(); sys.exit(9)"), session: session) { events.append($0) }
        XCTAssertEqual(controller.manageSession(d), DisplayExit.remanage)
        XCTAssertEqual(events, [])
        XCTAssertNotEqual(access("\(root)/ran", F_OK), 0)
    }

    func testGreeterThatDiesAfterAuthenticationClosesTheSession() throws {
        var events: [String] = []
        let program = try greeter("ask(); reply(5, 'niels'); ask(); reply(5, 'secret'); ask(); os.abort()")
        let (controller, d) = controller(greeter: program) { events.append($0) }
        XCTAssertEqual(controller.manageSession(d), DisplayExit.remanage)
        XCTAssertEqual(events, ["niels/secret", "open", "close"])
    }

    func testStartupScriptCanRefuseTheSession() throws {
        var events: [String] = []
        let program = try greeter("ask(); reply(5, 'niels'); ask(); reply(5, 'secret'); ask(); reply(2); sys.exit(0)")
        let (controller, d) = controller(greeter: program, session: script("session", "touch \(root)/ran"),
                                         startup: script("startup", "exit 1")) { events.append($0) }
        XCTAssertEqual(controller.manageSession(d), DisplayExit.obeySession)
        XCTAssertNotEqual(access("\(root)/ran", F_OK), 0)
        XCTAssertEqual(events.last, "close")
    }

    func testTerminationStopsTheWholeSession() throws {
        var events: [String] = []
        let program = try greeter("ask(); reply(5, 'niels'); ask(); reply(5, 'secret'); ask(); reply(2); sys.exit(0)")
        // Сесията праща SIGTERM на процеса на дисплея, докато още работи.
        let session = script("session", "trap '' TERM\nkill -TERM \(getpid())\nsleep 60")
        let (controller, d) = controller(greeter: program, session: session,
                                         reset: script("reset", "touch \(root)/reset-ran")) { events.append($0) }
        let start = monotonicSeconds()
        XCTAssertEqual(controller.manageSession(d), DisplayExit.unmanage)
        XCTAssertLessThan(monotonicSeconds() - start, 20)
        XCTAssertEqual(events.last, "close")
        XCTAssertEqual(access("\(root)/reset-ran", F_OK), 0)
    }

    func testGreeterExitCodes() throws {
        for (code, expected) in [(1, DisplayExit.openFailed), (3, DisplayExit.unmanage), (4, DisplayExit.suspend),
                                 (13, DisplayExit.shutdown), (14, DisplayExit.reboot), (77, DisplayExit.remanage)] {
            let (controller, d) = controller(greeter: try greeter("sys.exit(\(code))")) { _ in }
            XCTAssertEqual(controller.manageSession(d), expected, "code \(code)")
        }
    }

    func testGreeterEnvironment() {
        let (controller, d) = controller(greeter: "x") { _ in }
        var resources = SessionResources()
        var env = controller.greeterEnvironment(d, resources, ProcessEnvironment(), authority: "/key")
        XCTAssertEqual(env.get("XAUTHORITY"), "/key")
        XCTAssertEqual(env.get(GreeterVariable.allowShutdown), "True")
        XCTAssertEqual(SessionChoice.decode(env.get(GreeterVariable.sessions)!).map(\.code), [9, 12, 6])
        // Отдалечен дисплей не може да спира машината и не вижда потребителите.
        d.displayType = DisplayType(location: .foreign)
        resources = SessionResources()
        env = controller.greeterEnvironment(d, resources, ProcessEnvironment(), authority: nil)
        XCTAssertEqual(env.get(GreeterVariable.allowShutdown), "False")
        XCTAssertEqual(env.get(GreeterVariable.showUsers), "False")
        XCTAssertNil(env.get("XAUTHORITY"))
    }

    func testAlternativeDesktops() {
        for directory in ["config", "config/C", "config/C/Xresources.d"] { mkdir("\(root)/\(directory)", 0o755) }
        func write(_ name: String, _ text: String) {
            let fd = open("\(root)/config/C/Xresources.d/\(name)", O_WRONLY | O_CREAT, 0o644)
            writeAll(fd: fd, text)
            close(fd)
        }
        write("Xresources.b", "Dtlogin*altDtName: Missing\nDtlogin*altDtKey: /no/such\nDtlogin*altDtStart: /no/such\n")
        write("Xresources.a", "Dtlogin*altDtName: Home on %DisplayName%\nDtlogin*altDtKey: /bin/sh\nDtlogin*altDtStart: /bin/sh -x\n")
        write("Xresources.c", "Dtlogin*altDtName: Third\nDtlogin*altDtStart: /bin/true\n")
        let (_, d) = controller(greeter: "x") { _ in }
        var paths = BuildPaths()
        paths.installationTop = root
        paths.configurationTop = "\(root)/none"
        let resources = SessionResources.load(display: d, paths: paths, logger: logger)
        XCTAssertEqual(resources.alternatives, [SessionChoice(code: 21, name: "Home on :7"),
                                                SessionChoice(code: 23, name: "Third")])
        XCTAssertEqual(resources.database.get(name: "Dtlogin.altDtStart1", class: "Dtlogin.AltDtStart1"), "/bin/sh -x")
        XCTAssertNil(resources.greeting(displayName: ":7"))
    }

    // MARK: тапет

    func testBackgroundIsRejectedWhenTheExporterMisbehaves() {
        let store = BackgroundStore(directory: "\(root)/var/greeter", logger: logger)
        func capture(_ body: String, seconds: Double = 5) -> Bool {
            store.capture(argv: [script("export", body)], environment: ProcessEnvironment(["PATH=/usr/bin:/bin"]),
                          user: nil, owner: nil, seconds: seconds)
        }
        XCTAssertTrue(capture("echo 'fill #3A6EA5'"))
        XCTAssertEqual(text("var/greeter/background"), "")
        XCTAssertFalse(capture("echo 'fill #3A6EA5'; exit 1"))
        XCTAssertFalse(capture("echo '../../etc/passwd #000000'"))
        XCTAssertFalse(capture("echo 'fill #3A6EA5'; exec sleep 60", seconds: 0.2))
        XCTAssertEqual(text("var/greeter/background.conf"), "fill #3A6EA5\n")
    }
}

/// PAM входът върху собствени модули.
final class PamLoginTests: XCTestCase {
    private final class Screen: LoginPrompter {
        var answers: [String?]
        var prompts: [String] = []
        var messages: [String] = []
        init(_ answers: [String?]) { self.answers = answers }
        func ask(_ prompt: String, echo: Bool) -> String? {
            prompts.append(prompt)
            return answers.isEmpty ? nil : answers.removeFirst()
        }
        func show(_ message: String) { messages.append(message) }
    }

    private var directory = ""

    override func setUp() {
        var template = Array("/tmp/dtlogin-pam-XXXXXX".utf8CString)
        directory = String(cString: mkdtemp(&template)!)
    }

    override func tearDown() { unlink(directory + "/dtlogin"); rmdir(directory) }

    private func login(_ configuration: String?, _ screen: Screen, name: String = "nobody") -> LoginAttempt {
        if let configuration {
            let fd = open(directory + "/dtlogin", O_WRONLY | O_CREAT | O_TRUNC, 0o644)
            writeAll(fd: fd, configuration)
            close(fd)
        }
        let loader = PAMConfigurationLoader(directories: [directory], files: [], requireTrustedOwner: false)
        return PamLoginAuthenticator(service: "dtlogin", loader: loader)
            .login(display: ManagedDisplay(name: ":0", displayClass: nil)!, name: name, prompter: screen)
    }

    func testPermittedLoginOpensAndClosesASession() {
        let attempt = login("""
        auth required swift:permit
        account required swift:permit
        session required swift:permit
        """, Screen([]))
        guard case .success(let session) = attempt else { return XCTFail("\(attempt)") }
        XCTAssertEqual(session.userName, "nobody")
        let entry = SystemUserDatabase().passwd(named: "nobody")!
        if geteuid() != 0 {
            XCTAssertEqual(session.open(identity: ProcessIdentity(entry), environment: ["A=b"]), ["A=b"])
        }
        session.close()
        session.close()
    }

    func testRefusals() {
        guard case .failure(let incorrect) = login("auth required swift:deny\n", Screen([])) else { return XCTFail() }
        XCTAssertTrue(incorrect.hasPrefix("Login incorrect"))
        guard case .failure(let denied) = login("auth required swift:permit\naccount required swift:deny\n", Screen([]))
        else { return XCTFail() }
        XCTAssertFalse(denied.hasPrefix("Login incorrect"))
    }

    /// Без настройка не влиза никой.
    func testMissingServiceFailsClosed() {
        guard case .failure = login(nil, Screen(["x"])) else { return XCTFail() }
    }

    func testClearDuringThePasswordPromptCancels() {
        let screen = Screen([nil])
        guard case .cancelled = login("auth required swift:unix\n", screen, name: "no-such-user") else { return XCTFail() }
        XCTAssertEqual(screen.prompts.count, 1)
        XCTAssertTrue(screen.prompts[0].lowercased().hasPrefix("password"))
    }

    func testRemoteHost() {
        let d = ManagedDisplay(name: "terminal:0", displayClass: nil)!
        d.displayType = DisplayType(location: .foreign)
        XCTAssertEqual(PamLoginAuthenticator.remoteHost(d), "terminal")
        d.displayType = DisplayType(location: .local)
        XCTAssertNil(PamLoginAuthenticator.remoteHost(d))
    }
}
