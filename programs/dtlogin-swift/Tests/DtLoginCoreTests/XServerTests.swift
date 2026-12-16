import XCTest
@testable import DtLoginCore
#if canImport(Glibc)
import Glibc
#endif

// MARK: фалшиви Xlib връзки

private final class FakeConnection: XConnection {
    var connectionNumber: Int32 = -1
    var screenCount = 1
    var children: [UInt: [UInt]] = [:]
    var killed: [UInt] = []
    var syncs = 0
    var ignoring: [Bool] = []
    var closed = false
    var noOp: () -> Bool = { true }
    var firstQueryDelay: UInt32 = 0
    private var firstQuery = true

    func rootWindow(screen: Int) -> UInt { 100 + UInt(screen) }
    func queryTree(window: UInt) -> [UInt]? {
        if firstQuery && firstQueryDelay > 0 { firstQuery = false; usleep(firstQueryDelay) }
        return children[window]
    }
    func killClient(_ resource: UInt) {
        killed.append(resource)
        for key in children.keys { children[key]?.removeAll { $0 == resource } }
    }
    func sync(discard: Bool) { syncs += 1 }
    func noOpSync() -> Bool { noOp() }
    func setIgnoreErrors(_ ignore: Bool) { ignoring.append(ignore) }
    func close() { closed = true }
}

private struct ClosureConnector: XConnector {
    var body: (String) -> XConnection?
    func open(displayName: String) -> XConnection? { body(displayName) }
}

final class XServerTests: XCTestCase {
    private var dir = ""
    private var created: [String] = []
    private var spawned: [pid_t] = []

    override func setUp() {
        var template = Array("/tmp/dtlogin-srv-XXXXXX".utf8CString)
        dir = template.withUnsafeMutableBufferPointer {
            String(cString: mkdtemp($0.baseAddress!)!)
        }
    }

    override func tearDown() {
        for pid in spawned { kill(pid, SIGKILL); var st: Int32 = 0; waitpid(pid, &st, 0) }
        for f in created { unlink(f) }
        rmdir(dir)
    }

    private var logPath: String { "\(dir)/log" }
    private func logger() -> Logger {
        if !created.contains(logPath) { created.append(logPath) }
        return Logger(config: LogConfig(errorLogFile: logPath))
    }
    private func logText() -> String {
        String(decoding: readFileBytes(logPath) ?? [], as: UTF8.self)
    }

    private func script(_ body: String) -> String {
        let path = "\(dir)/s\(created.count).sh"
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o755)
        writeAll(fd: fd, "#!/bin/sh\n\(body)\n")
        close(fd)
        chmod(path, 0o755)
        created.append(path)
        return path
    }

    private func makeDisplay(_ configure: (inout DisplayResources) -> Void = { _ in })
        -> ManagedDisplay
    {
        let d = DisplayList(logger: Logger()).new(name: ":0", displayClass: nil)!
        var r = DisplayResources()
        configure(&r)
        d.resources = r
        return d
    }

    private func manager(_ log: Logger? = nil,
                         connector: @escaping (String) -> XConnection? = { _ in nil })
        -> XServerManager
    {
        XServerManager(connector: ClosureConnector(body: connector),
                       pseudoUser: PseudoUser(uid: getuid(), gid: getgid()),
                       logger: log ?? logger())
    }

    // MARK: чисти функции

    func testLogOpenError() {
        XCTAssertTrue(logOpenError(count: 0))
        XCTAssertTrue(logOpenError(count: 10))
        XCTAssertFalse(logOpenError(count: 11))
        XCTAssertTrue(logOpenError(count: 20))
        XCTAssertFalse(logOpenError(count: 101))
        XCTAssertTrue(logOpenError(count: 150))
        XCTAssertFalse(logOpenError(count: 510))
        XCTAssertTrue(logOpenError(count: 600))
    }

    // MARK: pseudoReset

    func testPseudoResetKillsAllClients() {
        let c = FakeConnection()
        c.screenCount = 2
        c.children = [100: [1, 2, 3], 101: [4]]
        pseudoReset(c, logger: Logger())
        XCTAssertEqual(Set(c.killed), [1, 2, 3, 4])
        XCTAssertEqual(c.syncs, 1)
        XCTAssertEqual(c.ignoring, [true, false])
    }

    func testPseudoResetTimeoutIsLogged() {
        let c = FakeConnection()
        c.children = [100: [1]]
        c.firstQueryDelay = 1_200_000
        pseudoReset(c, logger: logger(), timeout: 0.2)
        XCTAssertTrue(logText().contains("Pseudo reset timed out."))
        XCTAssertEqual(c.ignoring, [true, false])
    }

    func testResetServerSkipsXdmcpDisplays() {
        let c = FakeConnection()
        c.children = [100: [1]]
        let m = manager()
        m.connection = c

        let xdmcp = makeDisplay()
        xdmcp.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)
        m.resetServer(xdmcp)
        XCTAssertTrue(c.killed.isEmpty)

        m.resetServer(makeDisplay())
        XCTAssertEqual(c.killed, [1])
    }

    // MARK: WaitForServer

    func testWaitForServerSuccessLocal() {
        let conn = FakeConnection()
        conn.connectionNumber = 0
        var registered: Int32?
        let m = manager(connector: { _ in conn })
        m.registerCloseOnFork = { registered = $0 }

        XCTAssertTrue(m.waitForServer(makeDisplay { $0.openTimeout = 2 }))
        XCTAssertTrue(m.connection === conn)
        XCTAssertEqual(registered, 0)
    }

    func testWaitForServerForeignRecordsPeerAndClearsCloexec() {
        var fds: [Int32] = [0, 0]
        #if canImport(Glibc)
        let stream = Int32(SOCK_STREAM.rawValue)
        #else
        let stream = SOCK_STREAM
        #endif
        XCTAssertEqual(socketpair(AF_UNIX, stream, 0, &fds), 0)
        defer { close(fds[0]); close(fds[1]) }
        _ = fcntl(fds[0], F_SETFD, FD_CLOEXEC)

        let conn = FakeConnection()
        conn.connectionNumber = fds[0]
        let m = manager(connector: { _ in conn })
        let d = makeDisplay()
        d.displayType = DisplayType(location: .foreign)

        XCTAssertTrue(m.waitForServer(d))
        XCTAssertEqual(d.peer?.family, AF_UNIX)
        XCTAssertEqual(fcntl(fds[0], F_GETFD), 0)
    }

    func testWaitForServerRetriesThenGivesUp() {
        var opens = 0
        var sleeps: [Int] = []
        let m = manager(connector: { _ in opens += 1; return nil })
        m.sleepSeconds = { sleeps.append($0) }

        let d = makeDisplay { $0.openRepeat = 3; $0.openDelay = 7; $0.openTimeout = 2 }
        XCTAssertFalse(m.waitForServer(d))
        XCTAssertEqual(opens, 3)
        XCTAssertEqual(sleeps, [7, 7, 7])
        XCTAssertTrue(logText().contains("Server open attempt #0 failed for :0, giving up"))
    }

    func testWaitForServerHungOpenIsAbortedAndClosedLater() {
        let late = FakeConnection()
        let m = manager(connector: { _ in usleep(1_300_000); return late })

        let d = makeDisplay { $0.openRepeat = 5; $0.openTimeout = 1 }
        XCTAssertFalse(m.waitForServer(d))
        let text = logText()
        XCTAssertTrue(text.contains("Hung in XOpenDisplay(:0) attempt #0, aborting."))
        XCTAssertNil(m.connection)

        usleep(700_000)               // закъсняло отваряне: връзката се затваря
        XCTAssertTrue(late.closed)
    }

    // MARK: PingServer

    func testPing() {
        let m = manager()
        m.pingTimeoutUnit = 0.2
        let d = makeDisplay { $0.pingTimeout = 1 }

        let alive = FakeConnection()
        XCTAssertTrue(m.pingServer(d, alternate: alive))

        let dead = FakeConnection()
        dead.noOp = { false }
        XCTAssertFalse(m.pingServer(d, alternate: dead))

        let blocked = FakeConnection()
        blocked.noOp = { usleep(600_000); return true }
        XCTAssertTrue(m.pingServer(d, alternate: blocked))        // блокиран: още е "жив"
        XCTAssertTrue(m.pingServer(d, alternate: alive))          // предишният още виси
        usleep(800_000)
        XCTAssertTrue(m.pingServer(d, alternate: alive))

        XCTAssertFalse(manager().pingServer(d))                   // няма връзка
    }

    // MARK: StartServer

    private func run(_ m: XServerManager, _ d: ManagedDisplay) -> (Bool, Double) {
        let t0 = Date0.now()
        let ok = m.startServerOnce(d)
        if d.serverPid > 0 { spawned.append(pid_t(d.serverPid)) }
        return (ok, Date0.now() - t0)
    }

    func testStartServerOnceStopsWaitingOnSigusr1() {
        let s = script("kill -USR1 $PPID\nexec /bin/sleep 30")
        let d = makeDisplay { $0.openDelay = 5 }
        d.argv = [s]
        let m = manager()

        let (ok, elapsed) = run(m, d)
        XCTAssertTrue(ok)
        XCTAssertGreaterThan(d.serverPid, 0)
        XCTAssertEqual(m.receivedUsr1, 1)
        XCTAssertLessThan(elapsed, 4)
    }

    func testStartServerOnceDetectsDeath() {
        let d = makeDisplay { $0.openDelay = 5 }
        d.argv = [script("exit 0")]
        let m = manager()

        let (ok, elapsed) = run(m, d)
        XCTAssertFalse(ok)
        XCTAssertLessThan(elapsed, 4)
        XCTAssertTrue(logText().contains("Server unexpectedly died"))
    }

    func testStartServerOnceTimesOutButIsAlive() {
        let d = makeDisplay { $0.openDelay = 1 }
        d.argv = [script("exec /bin/sleep 30")]
        let (ok, elapsed) = run(manager(), d)
        XCTAssertTrue(ok)
        XCTAssertGreaterThanOrEqual(elapsed, 0.9)
    }

    func testStartServerOnceNoArguments() {
        let d = makeDisplay()
        XCTAssertFalse(manager().startServerOnce(d))
        XCTAssertTrue(logText().contains("StartServer(): no arguments"))
    }

    func testStartServerPassesAuthFileAndEnvironment() {
        let out = "\(dir)/out"
        created.append(out)
        let s = script("echo \"$@|$FOO\" > \(out)\nkill -USR1 $PPID\nexec /bin/sleep 30")
        let d = makeDisplay {
            $0.openDelay = 5
            $0.authFile = "/tmp/a b"
            $0.environStr = "FOO=bar"
        }
        d.argv = [s, ":0"]

        let (ok, _) = run(manager(), d)
        XCTAssertTrue(ok)
        let text = String(decoding: readFileBytes(out) ?? [], as: UTF8.self)
        XCTAssertEqual(text, ":0 -auth /tmp/a b|bar\n")
    }

    func testStartServerRetriesWithSleep() {
        let d = makeDisplay { $0.serverAttempts = 3; $0.openDelay = 5 }
        d.argv = ["/nonexistent/X"]
        var sleeps: [Int] = []
        let m = manager()
        m.sleepSeconds = { sleeps.append($0) }

        XCTAssertFalse(m.startServer(d))
        XCTAssertEqual(sleeps, [5, 5, 5])
    }
}

/// Монотонно време за измерване в тестовете (без Foundation).
private enum Date0 {
    static func now() -> Double {
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC, &ts)
        return Double(ts.tv_sec) + Double(ts.tv_nsec) / 1e9
    }
}
