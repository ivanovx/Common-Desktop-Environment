import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

final class DisplayManagerTests: XCTestCase {
    private struct NoConnector: XConnector { func open(displayName: String) -> XConnection? { nil } }
    private struct NoRunner: SessionRunner {
        func manageSession(_ d: ManagedDisplay) -> Int32 { 0 }
        func runChooser(_ d: ManagedDisplay) -> Int32 { 0 }
    }

    private var signals: [(pid_t, Int32)] = []
    private var commands: [[String]] = []
    private var commandResult: Int32? = 0
    private var clock = 1000
    private var nextPid: pid_t = 500
    private var startedServers = 0
    private var serverStarts = true

    private func make(_ resources: String = "") -> DisplayManager {
        let logger = Logger(config: LogConfig(errorLogFile: nil))
        let loader = ResourceLoader(argv: ["dtlogin", "-xrm", "Dtlogin*authorize: False"]
            + resources.split(separator: "\n").flatMap { ["-xrm", String($0)] }, logger: logger)
        loader.reinit()
        loader.loadDMResources()
        let access = AccessControl(accessFile: nil, logger: logger)
        let manager = DisplayManager(
            loader: loader, displays: DisplayList(logger: logger), sockets: XdmcpSockets(logger: logger), access: access,
            authorization: Authorization(authDir: nil),
            xserver: XServerManager(connector: NoConnector(), pseudoUser: PseudoUser(uid: 0, gid: 0), logger: logger),
            chooserService: ChooserService(registry: access.registry, logger: logger), logger: logger,
            makeRunner: { _ in NoRunner() })
        manager.killProcess = { [unowned self] in signals.append(($0, $1)) }
        manager.runCommand = { [unowned self] in commands.append($0); return commandResult }
        manager.now = { [unowned self] in clock }
        manager.sleepSeconds = { _ in }
        manager.forkProcess = { [unowned self] in nextPid += 1; return nextPid }
        manager.startServer = { [unowned self] d in
            startedServers += 1
            guard serverStarts else { return false }
            d.serverPid = 100
            return true
        }
        return manager
    }

    private func local(_ manager: DisplayManager) -> ManagedDisplay {
        let d = manager.displays.new(name: ":0", displayClass: nil)!
        d.displayType = DisplayType(location: .local)
        d.argv = ["/usr/bin/X", ":0"]
        return d
    }

    private func status(exit code: Int32) -> Int32 { code << 8 }

    func testServerIsStartedOnceAndKeptBetweenSessions() {
        let manager = make()
        let d = local(manager)
        manager.startDisplays()
        XCTAssertEqual(d.status, .running)
        XCTAssertEqual(d.pid, 501)
        manager.processChildDeath(pid: 501, status: status(exit: DisplayExit.obeySession))
        XCTAssertEqual(d.status, .notRunning)
        manager.startDisplays()
        XCTAssertEqual(d.pid, 502)
        XCTAssertEqual(startedServers, 1)
        XCTAssertTrue(signals.isEmpty)
    }

    func testReserverRestartsTheServer() {
        let manager = make()
        let d = local(manager)
        manager.startDisplays()
        manager.processChildDeath(pid: 501, status: status(exit: DisplayExit.reserver))
        XCTAssertEqual(d.status, .phoenix)
        XCTAssertEqual(signals.first?.0, 100)
        manager.startDisplays()                       // сървърът още не е спрял
        XCTAssertEqual(startedServers, 1)
        manager.processChildDeath(pid: 100, status: 0)
        manager.startDisplays()
        XCTAssertEqual(startedServers, 2)
    }

    /// C пращаше kill(-1), когато няма процес за дисплея.
    func testServerDeathNeverSignalsEveryProcess() {
        let manager = make()
        let d = local(manager)
        manager.startDisplays()
        d.pid = -1
        manager.processChildDeath(pid: 100, status: SIGKILL)
        manager.stopDisplay(d)
        XCTAssertFalse(signals.contains { $0.0 <= 0 })
    }

    func testDisplayThatCannotOpenIsGivenUp() {
        let manager = make("Dtlogin*startAttempts: 1")
        let d = local(manager)
        manager.startDisplays()
        manager.processChildDeath(pid: 501, status: status(exit: DisplayExit.openFailed))
        XCTAssertEqual(d.status, .suspended)
        serverStarts = false
        manager.processChildDeath(pid: 100, status: 0)
        manager.startDisplays()
        XCTAssertFalse(manager.displays.anyDisplaysLeft)
    }

    func testShutdownOnlyForLocalDisplaysThatMayDoIt() {
        let manager = make("Dtlogin.shutdownCommand: /bin/halt-stub now\nDtlogin.rebootCommand: /bin/reboot-stub")
        let d = local(manager)
        manager.startDisplays()
        manager.processChildDeath(pid: 501, status: status(exit: DisplayExit.shutdown))
        XCTAssertEqual(commands, [["/bin/halt-stub", "now"]])
        manager.startDisplays()                       // екранът не се връща веднага
        XCTAssertEqual(d.pid, -1)

        commands = []
        let remote = manager.displays.new(name: "terminal:0", displayClass: nil)!
        remote.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)
        manager.startDisplay(remote)
        manager.processChildDeath(pid: pid_t(remote.pid), status: status(exit: DisplayExit.reboot))
        XCTAssertEqual(commands, [])
    }

    func testFailedShutdownBringsTheScreenBack() {
        commandResult = 1
        let manager = make("Dtlogin.shutdownCommand: /bin/halt-stub")
        let d = local(manager)
        manager.startDisplays()
        manager.processChildDeath(pid: 501, status: status(exit: DisplayExit.shutdown))
        manager.startDisplays()
        XCTAssertEqual(d.pid, 502)
    }

    func testShutdownCanBeForbidden() {
        let manager = make("Dtlogin.shutdownCommand: /bin/halt-stub\nDtlogin*allowShutdown: False")
        _ = local(manager)
        manager.startDisplays()
        manager.processChildDeath(pid: 501, status: status(exit: DisplayExit.shutdown))
        XCTAssertEqual(commands, [])
    }

    func testStopAllRemovesEverything() {
        let manager = make()
        _ = local(manager)
        manager.startDisplays()
        manager.stopAll()
        XCTAssertEqual(signals.map(\.0), [501, 501, 100, 100])
        manager.processChildDeath(pid: 100, status: 0)
        XCTAssertTrue(manager.displays.anyDisplaysLeft)   // сесията още се затваря
        manager.processChildDeath(pid: 501, status: 0)
        XCTAssertFalse(manager.displays.anyDisplaysLeft)
    }

    /// Истински fork: кодът на процеса за дисплея стига до демона.
    func testRunsTheDisplayProcess() {
        let manager = make("Dtlogin*openRepeat: 1\nDtlogin*openDelay: 0\nDtlogin*startAttempts: 1")
        manager.forkProcess = { fork() }
        let d = local(manager)
        manager.startDisplays()
        var status: Int32 = 0
        XCTAssertEqual(waitpid(pid_t(d.pid), &status, 0), pid_t(d.pid))
        // Няма X сървър.
        XCTAssertEqual(ProcessResult(status: status).exitCode, DisplayExit.openFailed)
    }
}

final class GreeterTests: XCTestCase {
    func testWireRoundTrip() {
        let requests: [GreeterRequest] = [
            .exit, .hostname, .expiredPassword, .message(id: 3, text: "Грешна парола"),
            .challenge(echo: true, id: 1, text: "Login:", userName: "niels"),
            .challenge(echo: false, id: 2, text: "Password:", userName: nil),
        ]
        for request in requests { XCTAssertEqual(GreeterWire.decodeRequest(GreeterWire.encode(request)), request) }
        let responses: [GreeterResponse] = [.exit, .message, .clear, .challenge("парола"), .challenge(""), .language("bg_BG.UTF-8")]
        for response in responses { XCTAssertEqual(GreeterWire.decodeResponse(GreeterWire.encode(response)), response) }
    }

    func testWireRejectsDamagedPackets() {
        var packet = GreeterWire.encode(.challenge("secret"))
        packet[4] = 200
        XCTAssertNil(GreeterWire.decodeResponse(packet))
        XCTAssertNil(GreeterWire.decodeResponse([5, 0, 4, 0]))
        XCTAssertNil(GreeterWire.decodeResponse([]))
        // Дългият текст остава валиден UTF-8 в рамките на пакета.
        let long = GreeterWire.encode(.message(id: 0, text: String(repeating: "я", count: 1000)))
        XCTAssertLessThanOrEqual(long.count, GreeterWire.maxLength)
        guard case .message(_, let text)? = GreeterWire.decodeRequest(long) else { return XCTFail() }
        XCTAssertTrue(text.allSatisfy { $0 == "я" })
    }

    func testPacketReader() {
        var fds: [Int32] = [0, 0]
        XCTAssertEqual(pipe(&fds), 0)
        GreeterWire.write(GreeterWire.encode(.challenge("a")) + GreeterWire.encode(.clear) + [1, 0, 255, 255], to: fds[1])
        XCTAssertEqual(GreeterWire.readPacket(fd: fds[0]).flatMap(GreeterWire.decodeResponse), .challenge("a"))
        XCTAssertEqual(GreeterWire.readPacket(fd: fds[0]).flatMap(GreeterWire.decodeResponse), .clear)
        XCTAssertNil(GreeterWire.readPacket(fd: fds[0]))
        close(fds[0]); close(fds[1])
    }

    private let askLogin = GreeterRequest.challenge(echo: true, id: GreeterPrompt.login, text: "Login:", userName: nil)
    private let askPassword = GreeterRequest.challenge(echo: false, id: GreeterPrompt.password, text: "Password:", userName: nil)

    func testBothFieldsAreSentInTurn() {
        var c = GreeterConversation()
        _ = c.receive(askLogin)
        XCTAssertEqual(c.submit(login: "niels", password: "secret"), [.send(.challenge("niels"))])
        XCTAssertTrue(c.isBusy)
        XCTAssertEqual(c.receive(askPassword), [.send(.challenge("secret"))])
        XCTAssertEqual(c.receive(.message(id: 0, text: "Login incorrect")), [.showMessage("Login incorrect"), .clearPassword, .focusPassword, .send(.message)])
        XCTAssertEqual(c.submit(login: "niels", password: "better"), [])       // чака въпроса
        XCTAssertEqual(c.receive(askLogin), [.send(.challenge("niels"))])
        XCTAssertEqual(c.receive(askPassword), [.send(.challenge("better"))])
        XCTAssertEqual(c.receive(.exit), [.send(.exit), .finish])
    }

    func testPasswordIsAskedForSeparately() {
        var c = GreeterConversation()
        _ = c.receive(askLogin)
        XCTAssertEqual(c.submit(login: "", password: ""), [.focusLogin])
        _ = c.submit(login: "niels", password: "")
        XCTAssertEqual(c.receive(askPassword), [.prompt(nil, echo: false), .clearPassword, .focusPassword])
        // Празната парола е отговор, а не повод за втори въпрос.
        XCTAssertEqual(c.submit(login: "niels", password: ""), [.send(.challenge(""))])
    }

    func testChangingTheNameRestartsTheAttempt() {
        var c = GreeterConversation()
        _ = c.receive(askLogin)
        _ = c.submit(login: "niels", password: "")
        _ = c.receive(askPassword)
        XCTAssertEqual(c.submit(login: "root", password: "x"), [.send(.clear)])
        XCTAssertEqual(c.receive(askLogin), [.send(.challenge("root"))])
    }

    /// Старата парола не бива да отиде като отговор на "New password:".
    func testOtherPromptsNeverReceiveTheTypedPassword() {
        var c = GreeterConversation()
        _ = c.receive(askLogin)
        _ = c.submit(login: "niels", password: "old")
        let prompt = GreeterRequest.challenge(echo: false, id: GreeterPrompt.other, text: "New password:", userName: nil)
        XCTAssertEqual(c.receive(prompt), [.prompt("New password:", echo: false), .clearPassword, .focusPassword])
        XCTAssertEqual(c.submit(login: "niels", password: "new"), [.send(.challenge("new"))])
        XCTAssertEqual(c.receive(askLogin), [.prompt(nil, echo: false), .clearPassword, .focusPassword])
    }

    /// Паролата, въведена след отказа, не се трие от закъснелия въпрос за име.
    func testRefusedPasswordIsDiscardedOnce() {
        var c = GreeterConversation()
        XCTAssertEqual(c.receive(askLogin), [.prompt(nil, echo: false)])
        _ = c.submit(login: "niels", password: "wrong")
        _ = c.receive(askPassword)
        XCTAssertTrue(c.receive(.message(id: 0, text: "Login incorrect")).contains(.clearPassword))
        XCTAssertEqual(c.receive(askLogin), [.prompt(nil, echo: false)])
    }

    func testLanguageIsSentWhenTheNameIsAskedFor() {
        var c = GreeterConversation()
        _ = c.receive(askLogin)
        _ = c.submit(login: "niels", password: "")
        _ = c.receive(askPassword)
        XCTAssertEqual(c.choose(language: "bg_BG"), [.send(.clear)])
        XCTAssertEqual(c.receive(askLogin), [.send(.language("bg_BG")), .reload])
    }

    func testClear() {
        var c = GreeterConversation()
        _ = c.receive(askLogin)
        XCTAssertFalse(c.clear().contains(.send(.clear)))
        _ = c.submit(login: "niels", password: "")
        _ = c.receive(askPassword)
        XCTAssertTrue(c.clear().contains(.send(.clear)))
    }

    func testBackgroundSettings() {
        XCTAssertEqual(BackgroundSettings("fill #3A6EA5\n"), BackgroundSettings(mode: "fill", color: 0x3A6EA5))
        XCTAssertEqual(BackgroundSettings(mode: "tile", color: 0xFF).line, "tile #0000FF\n")
        for bad in ["", "fill", "fill 3A6EA5", "a/b #000000", "fill #00000G", "fill #000000 x"] {
            XCTAssertNil(BackgroundSettings(bad), bad)
        }
    }
}
