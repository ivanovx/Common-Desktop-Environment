import CDEFreedesktop
import CDEWork
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

struct SessionOptions {
    var windowManager: String?
    var panel: String?
    /// Background and desktop icons; "none" switches them off.
    var desktop: String?
    var display: String?
    /// -session: current, home, display-current or display-home.
    var session: String?
    /// -norestore: start the system default session, save nothing.
    var noRestore = false
    var windowManagerTimeout = 15
    var windowManagerTimeoutExplicit = false
    var dryRun = false
    var help = false
}

enum SessionError: Error, CustomStringConvertible {
    case usage(String)
    case missingExecutable(String)

    var description: String {
        switch self {
        case .usage(let message): return message
        case .missingExecutable(let path): return "executable not found or not executable: \(path)"
        }
    }
}

func resourceValue(_ name: String, in files: [URL], resourceDatabase: String? = nil) -> String? {
    var sources: [String] = []
    let environmentFile = ProcessInfo.processInfo.environment["XENVIRONMENT"]
    if let environmentFile,
       let contents = try? String(contentsOfFile: environmentFile, encoding: .utf8) {
        sources.append(contents)
    }
    if let resourceDatabase { sources.append(resourceDatabase) }
    sources += files
        .filter { $0.path != environmentFile }
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    for contents in sources {
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("!") else { continue }
            let pair = line.split(maxSplits: 1, whereSeparator: { $0 == ":" || $0 == "=" })
            guard pair.count == 2,
                  pair[0].trimmingCharacters(in: .whitespaces) == name else { continue }
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
    }
    return nil
}

func currentXResourceDatabase() -> String? {
    guard let xrdb = executablePath("xrdb") else { return nil }
    // Not Foundation's Process: see ShortCommand.
    guard let result = ShortCommand.run(xrdb, ["-query"], capture: true, quietErrors: true),
          result.status ?? 0 == 0 else { return nil }
    return String(data: result.output, encoding: .utf8)
}

func configFiles() -> [URL] {
    let home = userHomeDirectory()
    var files = [home.appendingPathComponent(".Xresources"), home.appendingPathComponent(".Xdefaults")]
    if let xenvironment = ProcessInfo.processInfo.environment["XENVIRONMENT"] {
        files.insert(URL(fileURLWithPath: xenvironment), at: 0)
    }
    let environment = ProcessInfo.processInfo.environment
    let prefix = environment["CDE_INSTALLATION_TOP"]
        ?? executablePath(CommandLine.arguments.first ?? "dtsession-swift")
            .map { URL(fileURLWithPath: $0).deletingLastPathComponent().deletingLastPathComponent().path }
        ?? "/usr/dt"
    let configRoots = (environment["DT_CONFIG_PATH"] ?? "")
        .split(whereSeparator: \.isWhitespace).map(String.init).reversed()
    for root in configRoots {
        files.append(URL(fileURLWithPath: root).appendingPathComponent("dtsession-swift.resources"))
    }
    files.append(URL(fileURLWithPath: prefix).appendingPathComponent("config/dtsession-swift.resources"))
    return files
}

func parseArguments(_ args: [String]) throws -> SessionOptions {
    var result = SessionOptions()
    var index = 0
    while index < args.count {
        let option = args[index]
        index += 1
        switch option {
        case "--help", "-h": result.help = true
        case "--dry-run": result.dryRun = true
        case "-norestore", "--norestore": result.noRestore = true
        case "-session", "--session":
            guard index < args.count else { throw SessionError.usage("\(option) requires a value") }
            result.session = args[index]
            index += 1
        case "--wm", "--panel", "--desktop", "--display", "--wm-timeout":
            guard index < args.count else { throw SessionError.usage("\(option) requires a value") }
            let value = args[index]
            index += 1
            switch option {
            case "--wm": result.windowManager = value
            case "--panel": result.panel = value
            case "--desktop": result.desktop = value
            case "--display": result.display = value
            default:
                guard let seconds = Int(value), (1...300).contains(seconds) else {
                    throw SessionError.usage("--wm-timeout must be between 1 and 300 seconds")
                }
                result.windowManagerTimeout = seconds
                result.windowManagerTimeoutExplicit = true
            }
        default: throw SessionError.usage("unknown option: \(option)")
        }
    }
    return result
}

func splitCommand(_ command: String) -> [String] {
    // Resource commands in CDE are conventionally whitespace-separated. Preserve quoted
    // arguments so paths and arguments with spaces remain usable without invoking a shell.
    var words: [String] = []
    var current = ""
    var quote: Character?
    var escaped = false
    for character in command {
        if escaped { current.append(character); escaped = false; continue }
        if character == "\\" { escaped = true; continue }
        if let activeQuote = quote {
            if character == activeQuote { quote = nil } else { current.append(character) }
        } else if character == "\"" || character == "'" {
            quote = character
        } else if character.isWhitespace {
            if !current.isEmpty { words.append(current); current = "" }
        } else {
            current.append(character)
        }
    }
    if escaped { current.append("\\") }
    if !current.isEmpty { words.append(current) }
    return words
}

func executablePath(_ command: String) -> String? {
    if command.contains("/") { return FileManager.default.isExecutableFile(atPath: command) ? command : nil }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
    for directory in path.split(separator: ":") {
        let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent(command).path
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return nil
}

func defaultWindowManager() -> String {
    var candidates: [String] = []
    if let ownPath = executablePath(CommandLine.arguments[0]) {
        let bin = URL(fileURLWithPath: ownPath).deletingLastPathComponent()
        candidates.append(bin.appendingPathComponent("dtwm-swift").path)
        candidates.append(bin.appendingPathComponent("mwm-swift").path)
        candidates.append(bin.appendingPathComponent("dtwm").path)
        candidates.append(bin.appendingPathComponent("mwm").path)
    }
    if let prefix = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"] {
        let bin = URL(fileURLWithPath: prefix).appendingPathComponent("bin")
        candidates.append(bin.appendingPathComponent("dtwm-swift").path)
        candidates.append(bin.appendingPathComponent("mwm-swift").path)
        candidates.append(bin.appendingPathComponent("dtwm").path)
        candidates.append(bin.appendingPathComponent("mwm").path)
    }
    candidates += [
        "/usr/dt/bin/dtwm-swift", "dtwm-swift",
        "/usr/dt/bin/mwm-swift", "mwm-swift",
        "/usr/dt/bin/dtwm", "dtwm", "/usr/dt/bin/mwm", "mwm",
    ]
    return candidates.first(where: { executablePath($0) != nil }) ?? "dtwm"
}

final class SessionSupervisor {
    private var children: [(name: String, process: Process, endsSessionOnExit: Bool)] = []
    private let exitLock = NSLock()
    private var signalSources: [DispatchSourceSignal] = []
    private let signalQueue = DispatchQueue(label: "dtsession-swift.signals")
    private let childExitGroup = DispatchGroup()
    private let shutdownCondition = NSCondition()
    private var isStopping = false
    private var isFinishing = false
    private var shutdownSaveCompleted = false
    private var shutdownSaveCancelled = false
    private var windowManagerStatus: Int32?
    private var windowManagerCommand: [String]?
    private var windowManagerReadyTimeout = 15
    private var windowManagerRestartAttempts = 0
    /// The session manager's window: dtwm and dtstyle talk to it.
    private var sessionWindow: SessionWindow?
    /// The session bus: Display_Lock, XSession_Exit, Resources_Reload, Save_Session.
    private var messaging: SessionMessaging?
    /// _DT_WM_READY messages seen so far.
    private let readyCondition = NSCondition()
    private var readyCount = 0
    /// The pre-XSMP clients asked to save, for the save in progress.
    private var proxyScan = ProxyClients.Scan()
    /// XSession_Exit requests waiting for the outcome of the logout.
    private var exitReplies: [(Bool) -> Void] = []
    /// C smState: a save or logout is in progress.
    private var busy = false
    private var displayName: String?
    private var xsmpServer: XSMPSessionServer?
    private var colorServer: ColorServer?
    private let sessionScripts = SessionScriptRunner()
    /// The session's paths, settings and resources; its X connection is
    /// used from several queues, so every use holds `sessionLock`.
    private let session: SessionManager?
    private let sessionLock = NSLock()

    init(session: SessionManager?) {
        self.session = session
        if let session {
            sessionScripts.setPaths(etc: session.paths.etcPath, exit: session.paths.exitPath)
        }
    }

    @discardableResult
    private func withSession<T>(_ body: (SessionManager) -> T) -> T? {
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

    /// Starts the clients of the restored session. The window manager,
    /// the panel and the desktop are started by the supervisor itself.
    private func restoreClients(_ clients: [ClientLaunch], excluding runningCommands: [String]) {
        let runningNames = Set(runningCommands.map { URL(fileURLWithPath: $0).lastPathComponent })
        for client in clients {
            guard let first = client.arguments.first else { continue }
            let executableName = URL(fileURLWithPath: first).lastPathComponent
            if runningNames.contains(executableName) ||
                ["dtwm", "dtwm-swift", "mwm", "mwm-swift", "dtpanel", "dtsession", "dtsession-swift"].contains(executableName) {
                continue
            }
            guard client.screen == 0 else {
                fputs("dtsession-swift: skipping \(executableName) saved for screen \(client.screen)\n", stderr)
                continue
            }
            guard isLocalSessionHost(client.host ?? "") else {
                fputs("dtsession-swift: skipping remote client \(executableName) on \(client.host ?? "")\n", stderr)
                continue
            }
            do {
                _ = try launch(
                    name: "restored client \(executableName)",
                    command: client.arguments,
                    endsSessionOnExit: false,
                    workingDirectory: client.workingDirectory,
                    clientID: client.clientID,
                    clientEnvironment: client.environment
                )
            } catch {
                fputs("dtsession-swift: could not restore \(executableName): \(error)\n", stderr)
            }
        }
    }

    /// The programs of the XDG autostart directories: update notifiers,
    /// policy agents, network applets. Those that a restored session has
    /// started already see to being single themselves.
    private func startAutostartEntries() {
        let environment = ProcessInfo.processInfo.environment
        let desktops = (environment["XDG_CURRENT_DESKTOP"] ?? "CDE").split(separator: ":").map(String.init)
        for entry in Autostart.entries(directories: BaseDirectories(environment: environment).configuration,
                                       desktops: desktops, path: environment["PATH"])
        // The session bus starts the accessibility bus when a program asks
        // for it; until then its two processes would only take memory.
        where entry.id != "at-spi-dbus-bus.desktop" {
            var command = entry.arguments()
            if entry.runsInTerminal { command = ["dtterm", "-e"] + command }
            do {
                _ = try launch(name: "autostart \(entry.id)", command: command, endsSessionOnExit: false,
                               workingDirectory: entry.value("Path"))
            } catch {
                fputs("dtsession-swift: could not start \(entry.path): \(error)\n", stderr)
            }
        }
    }

    /// The DiscardCommand properties of a backup that is removed; they run
    /// detached, as in C, and are not supervised.
    private func runDiscardCommands(_ database: String) {
        for command in SessionManager.discardCommands(in: database) {
            guard let executable = command.arguments.first, let resolved = executablePath(executable) else { continue }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: resolved)
            process.arguments = Array(command.arguments.dropFirst())
            if let directory = command.workingDirectory { process.currentDirectoryURL = URL(fileURLWithPath: directory) }
            do { try process.run() } catch {
                fputs("dtsession-swift: the DiscardCommand of \(executable) failed: \(error)\n", stderr)
            }
        }
    }

    private func isLocalSessionHost(_ host: String) -> Bool {
        guard !host.isEmpty else { return true }
        if host == "localhost" || host == "127.0.0.1" || host == "::1" { return true }
        let local = ProcessInfo.processInfo.hostName.lowercased()
        let requested = host.lowercased()
        return requested == local || requested.split(separator: ".").first == local.split(separator: ".").first
    }

    private func readyCount(locked: Bool) -> Int {
        readyCondition.lock()
        defer { readyCondition.unlock() }
        return readyCount
    }

    /// Waits until a _DT_WM_READY newer than `count` arrives, the WM exits,
    /// or `timeout` seconds pass.
    private func waitForWindowManagerReady(after count: Int, process: Process, timeout: Int) -> Bool {
        let deadline = Date().addingTimeInterval(TimeInterval(timeout))
        readyCondition.lock()
        defer { readyCondition.unlock() }
        while readyCount <= count {
            if !process.isRunning { return false }
            let next = min(deadline, Date().addingTimeInterval(0.25))
            if !readyCondition.wait(until: next) && Date() >= deadline { return readyCount > count }
        }
        return true
    }

    // MARK: - messages (SmCommun.c)

    /// What dtwm and dtstyle send to the session window.
    private func handleSessionWindowEvent(_ event: SessionWindowEvent) {
        switch event {
        case .windowManagerReady:
            readyCondition.lock()
            readyCount += 1
            readyCondition.broadcast()
            readyCondition.unlock()
        case .exitSession:
            print("dtsession-swift: window manager requested session exit")
            BackgroundWork.run { self.finishSession() }
        case .lockDisplay:
            lockDisplay()
        case .windowAcknowledged:
            break
        case .saveToHome(let startState, let confirmMode):
            BackgroundWork.run {
                self.saveSession(shutdown: false, saveType: 1, interactStyle: 0, fast: false,
                                 homeSave: (startState, confirmMode))
            }
        case .restoreDefault(let which):
            withSession { $0.restoreDefault(which) }
        case .stateChanged(let state, let flags):
            withSession { $0.stateChanged(state, flags: flags) }
        case .saverListChanged(let list):
            withSession { $0.saverListChanged(list) }
        case .settingsChanged(let which):
            withSession { $0.settingsChanged(which) }
        }
    }

    /// The requests from the session bus.
    private func handleSessionRequest(_ request: SessionRequest) {
        switch request {
        case .lockDisplay:
            lockDisplay()
        case .exitSession(let finish):
            exitLock.lock()
            exitReplies.append(finish)
            exitLock.unlock()
            BackgroundWork.run { self.finishSession() }
        case .reloadResources:
            BackgroundWork.run {
                guard self.enterBusy() else { return }
                self.withSession { $0.reloadResources() }
                self.leaveBusy()
            }
        case .saveSession(let save):
            BackgroundWork.run {
                if let count = save.numSessionsBackedup { self.withSession { $0.setNumberOfBackups(count) } }
                if save.shutdown {
                    self.finishSession()
                } else {
                    self.saveSession(shutdown: false, saveType: save.saveType,
                                     interactStyle: save.interactStyle, fast: save.fast, homeSave: nil)
                }
            }
        }
    }

    /// The screen lock is stage 4 of the migration (SmLock, SmAuth).
    private func lockDisplay() {
        fputs("dtsession-swift: lock request received; the Swift screen lock is not implemented yet\n", stderr)
    }

    private func enterBusy() -> Bool {
        exitLock.lock()
        defer { exitLock.unlock() }
        guard !busy, !isFinishing, !isStopping else { return false }
        busy = true
        return true
    }

    private func leaveBusy() {
        exitLock.lock()
        busy = false
        exitLock.unlock()
    }

    /// A save while the session goes on (dtstyle, Save_Session): the
    /// directory, the pre-XSMP clients, then XSMP; the rest is
    /// `completeSave` when the XSMP clients are done.
    private func saveSession(shutdown: Bool, saveType: Int32, interactStyle: Int32, fast: Bool,
                             homeSave: (startState: Int, confirmMode: Int)?) {
        guard enterBusy() else { return }
        defer { leaveBusy() }
        messaging?.announce("DtActivity_Beginning")
        beginSave(shutdown: shutdown, homeSave: homeSave)
        if let xsmpServer, xsmpServer.connectedClientCount > 0,
           xsmpServer.startSave(saveType: saveType, shutdown: shutdown, interactStyle: interactStyle, fast: fast) {
            // SAVE_DONE completes it.
        } else {
            completeSave(shutdown: shutdown)
        }
    }

    /// `SetupSaveState` and `NotifyProxyClients`.
    private func beginSave(shutdown: Bool, homeSave: (startState: Int, confirmMode: Int)? = nil) {
        let prepared = withSession { session -> Bool in
            if let homeSave {
                return session.withHomeSave(startState: homeSave.startState, confirmMode: homeSave.confirmMode) {
                    session.prepareSave(shutdown: shutdown)
                }
            }
            return session.prepareSave(shutdown: shutdown)
        } ?? false
        var scan = ProxyClients.Scan()
        if prepared, let displayName {
            let timeout = withSession { $0.resources.saveYourselfTimeout } ?? 5
            scan = ProxyClients.notify(displayName: displayName, timeout: timeout)
        }
        exitLock.lock()
        proxyScan = scan
        exitLock.unlock()
    }

    @discardableResult
    private func launch(name: String, command: [String], endsSessionOnExit: Bool = true,
                        workingDirectory: String? = nil, clientID: String? = nil,
                        clientEnvironment: [String] = []) throws -> Process {
        guard let executable = command.first, let resolved = executablePath(executable) else {
            throw SessionError.missingExecutable(command.first ?? "")
        }
        let process = Process()
        let arguments = Array(command.dropFirst())
        process.executableURL = URL(fileURLWithPath: resolved)
        process.arguments = arguments
        var workingDirectoryIsDirectory = ObjCBool(false)
        if let workingDirectory,
           FileManager.default.fileExists(atPath: workingDirectory, isDirectory: &workingDirectoryIsDirectory),
           workingDirectoryIsDirectory.boolValue {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        }
        var environment = ProcessInfo.processInfo.environment
        for entry in clientEnvironment {
            guard let separator = entry.firstIndex(of: "=") else { continue }
            let key = String(entry[..<separator])
            guard !key.isEmpty, key != "DISPLAY", key != "SESSION_MANAGER", key != "SM_CLIENT_ID" else { continue }
            environment[key] = String(entry[entry.index(after: separator)...])
        }
        if let sessionManager = xsmpServer?.networkIDs {
            environment["SESSION_MANAGER"] = sessionManager
        }
        if let clientID { environment["SM_CLIENT_ID"] = clientID }
        process.environment = environment
        exitLock.lock()
        if isStopping {
            exitLock.unlock()
            throw SessionError.usage("session is already shutting down")
        }
        children.append((name, process, endsSessionOnExit))
        childExitGroup.enter()
        process.terminationHandler = { [weak self] child in
            guard let self else { return }
            self.exitLock.lock()
            if name == "window manager" { self.windowManagerStatus = child.terminationStatus }
            self.exitLock.unlock()
            print("dtsession-swift: \(name) exited (\(child.terminationStatus))")
            // A window manager exiting on its own must not be interpreted as
            // the user's logout request. Explicit session shutdown sets
            // isFinishing before stopping the WM, so every other WM exit can
            // take the supervised restart path regardless of exit status.
            let restarted = name == "window manager"
                && self.restartWindowManager(after: child.terminationStatus)
            if endsSessionOnExit && !restarted { self.finishSession() }
            self.childExitGroup.leave()
        }
        do {
            try process.run()
            exitLock.unlock()
            print("dtsession-swift: started \(name): \(([resolved] + arguments).joined(separator: " "))")
            return process
        } catch {
            process.terminationHandler = nil
            children.removeAll(where: { $0.process === process })
            childExitGroup.leave()
            exitLock.unlock()
            throw SessionError.missingExecutable("\(resolved): \(error)")
        }
    }

    /// A WM exit must not be interpreted as the user's request to log out.
    /// Try a small, bounded number of restarts so dtsession does not create an
    /// endless crash loop. Explicit logout is identified by isFinishing.
    private func restartWindowManager(after status: Int32) -> Bool {
        exitLock.lock()
        guard !isStopping, !isFinishing,
              windowManagerRestartAttempts < 2,
              let command = windowManagerCommand else {
            exitLock.unlock()
            return false
        }
        windowManagerRestartAttempts += 1
        let attempt = windowManagerRestartAttempts
        exitLock.unlock()

        fputs("dtsession-swift: window manager exited with status \(status); restart attempt \(attempt)/2\n", stderr)
        do {
            let before = readyCount(locked: true)
            let replacement = try launch(name: "window manager", command: command)
            if sessionWindow != nil {
                if !waitForWindowManagerReady(after: before, process: replacement,
                                              timeout: windowManagerReadyTimeout) {
                    fputs("dtsession-swift: restarted window manager did not report readiness\n", stderr)
                    if replacement.isRunning { replacement.terminate() }
                }
            }
            return true
        } catch {
            fputs("dtsession-swift: could not restart window manager: \(error)\n", stderr)
            return false
        }
    }

    private func stopAll() {
        exitLock.lock()
        guard !isStopping else { exitLock.unlock(); return }
        isStopping = true
        exitLock.unlock()
        let running = children.filter { $0.process.isRunning }
        for child in running { child.process.terminate() }
        BackgroundWork.run(after: 5) {
            for child in running where child.process.isRunning {
                _ = kill(child.process.processIdentifier, SIGKILL)
            }
        }
    }

    private func finishSession() {
        exitLock.lock()
        guard !isStopping, !isFinishing else { exitLock.unlock(); return }
        isFinishing = true
        exitLock.unlock()

        if let xsmpServer, xsmpServer.connectedClientCount > 0 {
            shutdownCondition.lock()
            shutdownSaveCompleted = false
            shutdownSaveCancelled = false
            shutdownCondition.unlock()
            // The directory the clients save into is ready before they are told.
            messaging?.announce("DtActivity_Beginning")
            beginSave(shutdown: true)
            if xsmpServer.startSave(shutdown: true, interactStyle: 2, fast: false) {
                shutdownCondition.lock()
                let deadline = Date().addingTimeInterval(15)
                while !shutdownSaveCompleted && !shutdownSaveCancelled {
                    if !shutdownCondition.wait(until: deadline) { break }
                }
                let cancelled = shutdownSaveCancelled
                let completed = shutdownSaveCompleted
                shutdownCondition.unlock()
                if cancelled {
                    exitLock.lock()
                    isFinishing = false
                    let replies = exitReplies
                    exitReplies = []
                    exitLock.unlock()
                    replies.forEach { $0(false) }
                    return
                }
                // A save that timed out is still written with what the
                // clients have set so far.
                if !completed {
                    completeSave(shutdown: true)
                    xsmpServer.tellClientsToExit()
                }
            } else {
                completeSave(shutdown: true)
                xsmpServer.tellClientsToExit()
            }
        } else {
            beginSave(shutdown: true)
            completeSave(shutdown: true)
        }
        exitLock.lock()
        let replies = exitReplies
        exitReplies = []
        exitLock.unlock()
        replies.forEach { $0(true) }
        sessionScripts.runExitOnce()
        stopAll()
    }

    /// `CompleteSave` with the clients connected now.
    private func completeSave(shutdown: Bool) {
        let clients = xsmpServer?.clientSnapshots() ?? []
        exitLock.lock()
        let scan = proxyScan
        proxyScan = ProxyClients.Scan()
        exitLock.unlock()
        let proxies = displayName.map { ProxyClients.records(displayName: $0, scan: scan) } ?? []
        withSession { session in
            session.completeSave(clients: clients, proxyClients: proxies, screens: scan.xsmpScreens,
                                 shutdown: shutdown, runDiscardCommands: { self.runDiscardCommands($0) })
        }
        messaging?.announce("DtActivity_Began")
    }

    private func handleXSMPEvent(_ event: Int32, client: UnsafeMutableRawPointer?,
                                 value: String?, first: Int32, second: Int32,
                                 third: Int32, fourth: Int32) {
        switch event {
        case XSMPEvent.registered.rawValue:
            print("dtsession-swift: XSMP client registered: \(value ?? "(no client ID)")")
        case XSMPEvent.saveRequest.rawValue:
            print("dtsession-swift: XSMP save request (type=\(first), shutdown=\(second != 0), interaction=\(third), fast=\((fourth & 1) != 0), global=\((fourth & 2) != 0))")
            // A global save request saves the session: its directory first.
            if (fourth & 2) != 0 { beginSave(shutdown: second != 0) }
        case XSMPEvent.saveDone.rawValue:
            if client == nil {
                print("dtsession-swift: XSMP save phase completed (success=\(first != 0))")
                if first != 0 { completeSave(shutdown: second != 0) }
                shutdownCondition.lock()
                shutdownSaveCompleted = true
                shutdownCondition.broadcast()
                shutdownCondition.unlock()
            }
        case XSMPEvent.phase2Request.rawValue:
            print("dtsession-swift: XSMP client requested save phase two")
        case XSMPEvent.interactRequest.rawValue:
            print("dtsession-swift: granted XSMP interaction request (dialog type=\(first))")
        case XSMPEvent.interactDone.rawValue:
            if first != 0 { print("dtsession-swift: XSMP client cancelled shutdown") }
        case XSMPEvent.closed.rawValue:
            print("dtsession-swift: XSMP client disconnected")
        case XSMPEvent.propertiesChanged.rawValue:
            print("dtsession-swift: XSMP client properties changed")
        case XSMPEvent.shutdownCancelled.rawValue:
            print("dtsession-swift: XSMP shutdown was cancelled")
            withSession { $0.cancelSave() }
            shutdownCondition.lock()
            shutdownSaveCancelled = true
            shutdownCondition.broadcast()
            shutdownCondition.unlock()
        default:
            break
        }
    }
}

private final class SessionScriptRunner {
    private let lock = NSLock()
    private var didRunExit = false
    private var runningScripts: [Process] = []
    private var sessionManager: String?
    private var explicitPaths: [String: String] = [:]

    /// sessionetc and sessionexit of the restored session.
    func setPaths(etc: String, exit: String) {
        lock.lock()
        explicitPaths = ["sessionetc": etc, "sessionexit": exit]
        lock.unlock()
    }

    func setSessionManager(_ value: String) {
        lock.lock()
        sessionManager = value
        lock.unlock()
    }

    func runExitOnce() {
        lock.lock()
        guard !didRunExit else { lock.unlock(); return }
        didRunExit = true
        lock.unlock()
        run("sessionexit")
    }

    func run(_ name: String) {
        let home = userHomeDirectory()
        let session = ProcessInfo.processInfo.environment["DTSESSION_SESSION"] ?? "current"
        let root = home.appendingPathComponent(".dt/sessions", isDirectory: true)
        let paths = [session, "current", "home"].reduce(into: [String]()) { result, item in
            let path = root.appendingPathComponent(item, isDirectory: true)
                .appendingPathComponent(name).path
            if !result.contains(path) { result.append(path) }
        }
        lock.lock()
        let explicit = explicitPaths[name]
        lock.unlock()
        let candidates = explicit.map { [$0] } ?? paths
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = [name]
        var environment = ProcessInfo.processInfo.environment
        lock.lock()
        let manager = sessionManager
        lock.unlock()
        if let manager { environment["SESSION_MANAGER"] = manager }
        process.environment = environment
        do {
            try process.run()
            lock.lock()
            runningScripts.append(process)
            lock.unlock()
            print("dtsession-swift: started \(name): \(path)")
        } catch {
            fputs("dtsession-swift: could not start \(name) at \(path): \(error)\n", stderr)
        }
    }
}

let usage = """
dtsession-swift — Swift session process supervisor (CDE)

Usage: dtsession-swift [--wm COMMAND] [--panel COMMAND] [--desktop COMMAND]
                       [--display NAME] [--wm-timeout SECONDS] [--dry-run]
                       [-session current|home|display-current|display-home]
                       [-norestore]

Reads Dtsession*wmStartupCommand, Dtsession*panelStartupCommand and
Dtsession*desktopStartupCommand ("none" for no desktop icons) from
$XENVIRONMENT, the X resource database, ~/.Xresources, and ~/.Xdefaults.
Defaults to dtwm-swift, then mwm-swift, whose built-in front panel is used: a
separate panel is started only when one is named, or for a window manager that
has none ("none" for no panel at all), after the CDE _DT_WM_READY handshake. Commands
are launched directly (without a shell).
"""

/// dtwm and mwm draw the front panel themselves: one process less, with a
/// connection, fonts and icons of its own.
func hasBuiltInPanel(_ windowManager: String) -> Bool {
    ["dtwm", "dtwm-swift", "mwm", "mwm-swift"].contains((windowManager as NSString).lastPathComponent)
}

// Line by line even into a pipe or a log file, so the messages keep their
// order against the clients' stderr.
setvbuf(stdout, nil, _IOLBF, 0)
do {
    var options = try parseArguments(Array(CommandLine.arguments.dropFirst()))
    if options.help { print(usage); exit(0) }
    if let display = options.display { setenv("DISPLAY", display, 1) }

    // SmMain.c: the session is chosen and its resources loaded before
    // anything reads them.
    var sessionManager: SessionManager?
    if !options.dryRun, let displayName = ProcessInfo.processInfo.environment["DISPLAY"], !displayName.isEmpty {
        sessionManager = SessionManager(displayName: displayName, sessionOption: options.session,
                                        noRestore: options.noRestore)
        if sessionManager == nil {
            fputs("dtsession-swift: cannot open display \(displayName); the session is not restored\n", stderr)
        }
        sessionManager?.restoreResources()
    }

    let resources = configFiles()
    let xResourceDatabase = currentXResourceDatabase()
    if !options.windowManagerTimeoutExplicit,
       let timeout = resourceValue("Dtsession*waitWmTimeout", in: resources, resourceDatabase: xResourceDatabase),
       let seconds = Int(timeout), (1...300).contains(seconds) {
        options.windowManagerTimeout = seconds
    }
    if options.windowManager == nil {
        options.windowManager = resourceValue("Dtsession*wmStartupCommand", in: resources, resourceDatabase: xResourceDatabase)
            ?? resourceValue("Dtsession.wmStartupCommand", in: resources, resourceDatabase: xResourceDatabase)
            ?? defaultWindowManager()
    }
    if options.panel == nil {
        options.panel = resourceValue("Dtsession*panelStartupCommand", in: resources, resourceDatabase: xResourceDatabase)
            ?? resourceValue("Dtsession.panelStartupCommand", in: resources, resourceDatabase: xResourceDatabase)
        let manager = splitCommand(options.windowManager ?? defaultWindowManager()).first ?? ""
        if options.panel == nil, !hasBuiltInPanel(manager) {
            var panelCandidates: [String] = []
            if let ownPath = executablePath(CommandLine.arguments[0]) {
                panelCandidates.append(URL(fileURLWithPath: ownPath).deletingLastPathComponent()
                    .appendingPathComponent("dtpanel").path)
            }
            if let prefix = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"] {
                panelCandidates.append(URL(fileURLWithPath: prefix).appendingPathComponent("bin/dtpanel").path)
            }
            panelCandidates += ["/usr/dt/bin/dtpanel", "dtpanel"]
            options.panel = panelCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        }
    }

    let wm = splitCommand(options.windowManager ?? defaultWindowManager())
    let panel = options.panel.map(splitCommand).flatMap { $0 == ["none"] ? nil : $0 }
    if options.desktop == nil {
        options.desktop = resourceValue("Dtsession*desktopStartupCommand", in: resources, resourceDatabase: xResourceDatabase)
            ?? resourceValue("Dtsession.desktopStartupCommand", in: resources, resourceDatabase: xResourceDatabase)
    }
    let desktop = options.desktop.map(splitCommand).flatMap { $0.isEmpty || $0 == ["none"] ? nil : $0 }
    guard !wm.isEmpty, panel?.isEmpty != true else { throw SessionError.usage("empty startup command") }
    var selectedWM = wm
    if executablePath(wm[0]) == nil {
        let fallback = defaultWindowManager()
        guard executablePath(fallback) != nil else { throw SessionError.missingExecutable(wm[0]) }
        fputs("dtsession-swift: cannot start '\(wm[0])'; falling back to '\(fallback)'\n", stderr)
        selectedWM = [fallback]
    }

    if options.dryRun {
        print("window manager: \(selectedWM.joined(separator: " "))")
        if let panel { print("panel: \(panel.joined(separator: " "))") }
        else { print("panel: \(hasBuiltInPanel(selectedWM[0]) ? "built into the window manager" : "not configured")") }
        print("desktop: \(desktop?.joined(separator: " ") ?? "not configured")")
        print("resources: \(resources.map(\.path).joined(separator: ", "))")
        print("X resource database: \(xResourceDatabase == nil ? "unavailable" : "loaded")")
        print("window manager ready timeout: \(options.windowManagerTimeout)s")
        exit(0)
    }
    let supervisor = SessionSupervisor(session: sessionManager)
    let status = try supervisor.run(windowManager: selectedWM, panel: panel, desktop: desktop,
                                    readyTimeout: options.windowManagerTimeout)
    withExtendedLifetime(supervisor) { exit(status) }
} catch {
    FileHandle.standardError.write(Data("dtsession-swift: \(error)\n\(usage)\n".utf8))
    exit(2)
}
