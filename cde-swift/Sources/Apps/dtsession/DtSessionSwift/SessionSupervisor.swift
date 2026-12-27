import CDEFreedesktop
import CDEWork
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

final class SessionSupervisor {
    var children: [(name: String, process: Process, endsSessionOnExit: Bool)] = []
    let exitLock = NSLock()
    private var signalSources: [DispatchSourceSignal] = []
    private let signalQueue = DispatchQueue(label: "dtsession-swift.signals")
    let childExitGroup = DispatchGroup()
    let shutdownCondition = NSCondition()
    var isStopping = false
    var isFinishing = false
    var shutdownSaveCompleted = false
    var shutdownSaveCancelled = false
    var windowManagerStatus: Int32?
    var windowManagerCommand: [String]?
    var windowManagerReadyTimeout = 15
    var windowManagerRestartAttempts = 0
    /// The session manager's window: dtwm and dtstyle talk to it.
    var sessionWindow: SessionWindow?
    /// The session bus: Display_Lock, XSession_Exit, Resources_Reload, Save_Session.
    var messaging: SessionMessaging?
    /// _DT_WM_READY messages seen so far.
    let readyCondition = NSCondition()
    var readyCount = 0
    /// The pre-XSMP clients asked to save, for the save in progress.
    var proxyScan = ProxyClients.Scan()
    /// XSession_Exit requests waiting for the outcome of the logout.
    var exitReplies: [(Bool) -> Void] = []
    /// C smState: a save or logout is in progress.
    var busy = false
    var displayName: String?
    var xsmpServer: XSMPSessionServer?
    private var colorServer: ColorServer?
    let sessionScripts = SessionScriptRunner()
    /// The session's paths, settings and resources; its X connection is
    /// used from several queues, so every use holds `sessionLock`.
    let session: SessionManager?
    private let sessionLock = NSLock()

    init(session: SessionManager?) {
        self.session = session
        if let session {
            sessionScripts.setPaths(etc: session.paths.etcPath, exit: session.paths.exitPath)
        }
    }

    @discardableResult
    func withSession<T>(_ body: (SessionManager) -> T) -> T? {
        guard let session else { return nil }
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return body(session)
    }

    func run(windowManager: [String], panel: [String]?, desktop: [String]?, readyTimeout: Int) throws -> Int32 {
        if let display = ProcessInfo.processInfo.environment["DISPLAY"], !display.isEmpty {
            print("dtsession-swift: display \(display)")
        }
        installSignalHandlers()
        ToolkitEnvironment.apply()
        var wmCommand = windowManager
        let wmName = URL(fileURLWithPath: wmCommand[0]).lastPathComponent
        if panel != nil, hasBuiltInPanel(wmName) {
            wmCommand += ["-xrm", "Dtwm*useFrontPanel: False"]
        }
        windowManagerCommand = wmCommand
        windowManagerReadyTimeout = readyTimeout
        let displayName = ProcessInfo.processInfo.environment["DISPLAY"]
        self.displayName = displayName
        if let displayName {
            sessionWindow = SessionWindow(displayName: displayName)
            if sessionWindow == nil { fputs("dtsession-swift: cannot make the session window\n", stderr) }
        }
        // As in C, the palette is ready before any client starts.
        if let displayName {
            colorServer = ColorServer.start(displayName: displayName)
            if colorServer == nil { fputs("dtsession-swift: the colour server did not start\n", stderr) }
        }
        // RestoreState: the server settings, then the clients to restart
        // (a CDE 1.0 session also gives dtwm its hints before it starts).
        withSession { $0.restoreSettings() }
        if let sessionWindow {
            withSession { session in
                session.sessionWindow = sessionWindow.window
                sessionWindow.setState(session.stateInfo)
                sessionWindow.setSaverList(session.saverList)
            }
            sessionWindow.startMonitoring { [weak self] event in self?.handleSessionWindowEvent(event) }
        }
        let restoredClients = withSession { $0.restoredClients() } ?? []

        let xsmp: XSMPSessionServer
        do {
            xsmp = try XSMPSessionServer { [weak self] event, client, value, first, second, third, fourth in
                self?.handleXSMPEvent(event, client: client, value: value,
                                      first: first, second: second,
                                      third: third, fourth: fourth)
            }
        } catch {
            sessionWindow?.close()
            sessionWindow = nil
            throw error
        }
        xsmpServer = xsmp
        sessionScripts.setSessionManager(xsmp.networkIDs)
        _ = setenv("SESSION_MANAGER", xsmp.networkIDs, 1)
        sessionWindow?.setSessionManager(xsmp.networkIDs)

        // StartMsgServer: the session bus before any client (started here
        // when the session has none).
        let messaging = SessionMessaging { [weak self] request in self?.handleSessionRequest(request) }
        messaging.start()
        self.messaging = messaging

        defer {
            messaging.stop()
            self.messaging = nil
            xsmpServer?.close()
            xsmpServer = nil
            sessionWindow?.close()
            sessionWindow = nil
            colorServer?.close()
            colorServer = nil
        }
        let readyBefore = readyCount(locked: true)
        let wm = try launch(name: "window manager", command: wmCommand)

        var wmReady = false
        if sessionWindow != nil {
            wmReady = waitForWindowManagerReady(after: readyBefore, process: wm, timeout: readyTimeout)
            if wmReady {
                restoreClients(restoredClients, excluding: [wmCommand.first, panel?.first].compactMap { $0 })
            } else if wm.isRunning {
                fputs("dtsession-swift: timed out waiting for _DT_WM_READY\n", stderr)
            }
        }
        // Before the panel, which is then mapped above it.
        if let desktop, wmReady {
            do { _ = try launch(name: "desktop", command: desktop, endsSessionOnExit: false) }
            catch { fputs("dtsession-swift: could not start desktop: \(error)\n", stderr) }
        }
        if let panel {
            if wmReady {
                do { _ = try launch(name: "panel", command: panel, endsSessionOnExit: false) }
                catch { fputs("dtsession-swift: could not start panel: \(error)\n", stderr) }
            } else {
                fputs("dtsession-swift: panel not started because the WM did not report readiness\n", stderr)
            }
        }

        if wmReady { startAutostartEntries() }
        sessionScripts.run("sessionetc")
        childExitGroup.wait()
        return windowManagerStatus ?? 0
    }

    private func installSignalHandlers() {
        for signalNumber in [SIGINT, SIGTERM, SIGHUP] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: signalQueue)
            source.setEventHandler { [weak self] in self?.finishSession() }
            source.resume()
            signalSources.append(source)
        }
    }

}
