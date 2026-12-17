import Dispatch
import DtsessionX11Bridge
import DtsessionXSMPBridge
import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

struct SessionOptions {
    var windowManager: String?
    var panel: String?
    /// Background and desktop icons; "none" switches them off.
    var desktop: String?
    var display: String?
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
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: xrdb)
    process.arguments = ["-query"]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    } catch {
        return nil
    }
}

func configFiles() -> [URL] {
    let home = userHomeDirectory()
    var files = [home.appendingPathComponent(".Xresources"), home.appendingPathComponent(".Xdefaults")]
    if let xauthority = ProcessInfo.processInfo.environment["XENVIRONMENT"] {
        files.insert(URL(fileURLWithPath: xauthority), at: 0)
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
    private var signalSources: [DispatchSourceSignal] = []
    private let exitLock = NSLock()
    private let childExitGroup = DispatchGroup()
    private let wmEventQueue = DispatchQueue(label: "dtsession-swift.x11")
    private let shutdownCondition = NSCondition()
    private var isStopping = false
    private var isFinishing = false
    private var shutdownSaveCompleted = false
    private var shutdownSaveCancelled = false
    private var windowManagerStatus: Int32?
    private var windowManagerCommand: [String]?
    private var windowManagerReadyTimeout = 15
    private var windowManagerRestartAttempts = 0
    private var wmBridge: OpaquePointer?
    private var wmEventSource: DispatchSourceRead?
    private var xsmpServer: XSMPSessionServer?
    private let sessionScripts = SessionScriptRunner()

    func run(windowManager: [String], panel: [String]?, desktop: [String]?, readyTimeout: Int) throws -> Int32 {
        if let display = ProcessInfo.processInfo.environment["DISPLAY"], !display.isEmpty {
            print("dtsession-swift: display \(display)")
        }
        installSignalHandlers()
        var wmCommand = windowManager
        let wmName = URL(fileURLWithPath: wmCommand[0]).lastPathComponent
        if panel != nil, ["dtwm", "dtwm-swift", "mwm", "mwm-swift"].contains(wmName) {
            wmCommand += ["-xrm", "Dtwm*useFrontPanel: False"]
        }
        windowManagerCommand = wmCommand
        windowManagerReadyTimeout = readyTimeout
        let displayName = ProcessInfo.processInfo.environment["DISPLAY"]
        let bridge: OpaquePointer?
        if let displayName {
            bridge = displayName.withCString { dtsession_wm_bridge_open($0) }
        } else {
            bridge = nil
        }
        wmBridge = bridge

        let xsmp: XSMPSessionServer
        do {
            xsmp = try XSMPSessionServer { [weak self] event, client, value, first, second, third, fourth in
                self?.handleXSMPEvent(event, client: client, value: value,
                                      first: first, second: second,
                                      third: third, fourth: fourth)
            }
        } catch {
            if let bridge { dtsession_wm_bridge_close(bridge); wmBridge = nil }
            throw error
        }
        xsmpServer = xsmp
        sessionScripts.setSessionManager(xsmp.networkIDs)
        _ = setenv("SESSION_MANAGER", xsmp.networkIDs, 1)
        if let bridge {
            let published = xsmp.networkIDs.withCString {
                dtsession_wm_bridge_set_session_manager(bridge, $0)
            }
            if published == 0 {
                fputs("dtsession-swift: could not publish SESSION_MANAGER on the X root window\n", stderr)
            }
        }
        defer {
            wmEventSource?.cancel()
            wmEventQueue.sync {}
            wmEventSource = nil
            xsmpServer?.close()
            xsmpServer = nil
            if let wmBridge { dtsession_wm_bridge_close(wmBridge); self.wmBridge = nil }
        }
        let wm = try launch(name: "window manager", command: wmCommand)

        var wmReady = false
        if let bridge {
            wmReady = waitForWindowManagerReady(bridge, process: wm, timeout: readyTimeout)
            if wmReady {
                monitorWindowManagerEvents(bridge)
                restoreSavedXSMPClients(excluding: [wmCommand.first, panel?.first].compactMap { $0 })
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

        sessionScripts.run("sessionetc")
        childExitGroup.wait()
        return windowManagerStatus ?? 0
    }

    private func installSignalHandlers() {
        for signalNumber in [SIGINT, SIGTERM, SIGHUP] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
            source.setEventHandler { [weak self] in self?.finishSession() }
            source.resume()
            signalSources.append(source)
        }
    }

    private func restoreSavedXSMPClients(excluding runningCommands: [String]) {
        let clients: [SessionDatabase.RestorableClient]
        do {
            clients = try SessionDatabase.loadRestorableClients()
        } catch {
            fputs("dtsession-swift: could not read XSMP session database: \(error)\n", stderr)
            return
        }
        let runningNames = Set(runningCommands.map { URL(fileURLWithPath: $0).lastPathComponent })
        for client in clients {
            let executableName = URL(fileURLWithPath: client.restartCommand[0]).lastPathComponent
            if runningNames.contains(executableName) ||
                ["dtwm", "dtwm-swift", "mwm", "mwm-swift", "dtpanel"].contains(executableName) {
                continue
            }
            guard client.screenNumber == 0 else {
                fputs("dtsession-swift: skipping \(client.program) saved for screen \(client.screenNumber)\n", stderr)
                continue
            }
            guard isLocalSessionHost(client.clientHost) else {
                fputs("dtsession-swift: skipping remote XSMP client \(client.program) on \(client.clientHost)\n", stderr)
                continue
            }
            do {
                _ = try launch(
                    name: "restored XSMP client \(client.program)",
                    command: client.restartCommand,
                    endsSessionOnExit: false,
                    workingDirectory: client.workingDirectory,
                    clientID: client.clientID,
                    clientEnvironment: client.environment
                )
            } catch {
                fputs("dtsession-swift: could not restore \(client.program): \(error)\n", stderr)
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

    private func waitForWindowManagerReady(_ bridge: OpaquePointer, process: Process,
                                           timeout: Int) -> Bool {
        var remaining = timeout * 1_000
        while remaining > 0 && process.isRunning {
            let interval = min(remaining, 250)
            let status = dtsession_wm_bridge_wait_ready(bridge, Int32(interval))
            if status == 1 { return true }
            if status < 0 { return false }
            remaining -= interval
        }
        return false
    }

    private func monitorWindowManagerEvents(_ bridge: OpaquePointer) {
        let descriptor = dtsession_wm_bridge_fd(bridge)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: wmEventQueue)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            switch dtsession_wm_bridge_next_event(bridge) {
            case 2:
                print("dtsession-swift: window manager requested session exit")
                self.finishSession()
            case 3:
                fputs("dtsession-swift: lock-display request received; Swift lock UI is not implemented yet\n", stderr)
            default:
                break
            }
        }
        source.resume()
        wmEventSource = source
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
        if wmBridge != nil {
            // The read source and the readiness wait share one X connection.
            // Pause the source so it cannot consume the replacement WM's
            // _DT_WM_READY message before the synchronous handshake sees it.
            wmEventSource?.cancel()
            wmEventQueue.sync {}
            wmEventSource = nil
        }
        do {
            let replacement = try launch(name: "window manager", command: command)
            if let wmBridge {
                if waitForWindowManagerReady(wmBridge, process: replacement,
                                             timeout: windowManagerReadyTimeout) {
                    monitorWindowManagerEvents(wmBridge)
                } else {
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
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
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
                    exitLock.unlock()
                    return
                }
                if completed { persistXSMPClients() }
                if !completed { xsmpServer.tellClientsToExit() }
            } else {
                xsmpServer.tellClientsToExit()
            }
        }
        sessionScripts.runExitOnce()
        stopAll()
    }

    private func persistXSMPClients() {
        guard let xsmpServer else { return }
        do {
            try SessionDatabase.save(xsmpServer.clientSnapshots())
        } catch {
            fputs("dtsession-swift: could not save XSMP session database: \(error)\n", stderr)
        }
    }

    private func handleXSMPEvent(_ event: Int32, client: UnsafeMutableRawPointer?,
                                 value: String?, first: Int32, second: Int32,
                                 third: Int32, fourth: Int32) {
        switch event {
        case Int32(DTSESSION_XSMP_REGISTERED):
            print("dtsession-swift: XSMP client registered: \(value ?? "(no client ID)")")
        case Int32(DTSESSION_XSMP_SAVE_REQUEST):
            print("dtsession-swift: XSMP save request (type=\(first), shutdown=\(second != 0), interaction=\(third), fast=\((fourth & 1) != 0), global=\((fourth & 2) != 0))")
        case Int32(DTSESSION_XSMP_SAVE_DONE):
            if client == nil {
                print("dtsession-swift: XSMP save phase completed (success=\(first != 0))")
                if first != 0 { persistXSMPClients() }
                shutdownCondition.lock()
                shutdownSaveCompleted = true
                shutdownCondition.broadcast()
                shutdownCondition.unlock()
            } else if first != 0 {
                persistXSMPClients()
            }
        case Int32(DTSESSION_XSMP_PHASE2_REQUEST):
            print("dtsession-swift: XSMP client requested save phase two")
        case Int32(DTSESSION_XSMP_INTERACT_REQUEST):
            print("dtsession-swift: granted XSMP interaction request (dialog type=\(first))")
        case Int32(DTSESSION_XSMP_INTERACT_DONE):
            if first != 0 { print("dtsession-swift: XSMP client cancelled shutdown") }
        case Int32(DTSESSION_XSMP_CLOSED):
            print("dtsession-swift: XSMP client disconnected")
            persistXSMPClients()
        case Int32(DTSESSION_XSMP_PROPERTIES_CHANGED):
            print("dtsession-swift: XSMP client properties changed")
            persistXSMPClients()
        case Int32(DTSESSION_XSMP_SHUTDOWN_CANCELLED):
            print("dtsession-swift: XSMP shutdown was cancelled")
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
        guard let path = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return }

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

Reads Dtsession*wmStartupCommand, Dtsession*panelStartupCommand and
Dtsession*desktopStartupCommand ("none" for no desktop icons) from
$XENVIRONMENT, the X resource database, ~/.Xresources, and ~/.Xdefaults.
Defaults to dtwm-swift, then mwm-swift, and starts dtpanel only after the CDE _DT_WM_READY handshake. Commands
are launched directly (without a shell).
"""

do {
    var options = try parseArguments(Array(CommandLine.arguments.dropFirst()))
    if options.help { print(usage); exit(0) }
    if let display = options.display { setenv("DISPLAY", display, 1) }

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
        if options.panel == nil {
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
    let panel = options.panel.map(splitCommand)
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
        else { print("panel: not configured") }
        print("desktop: \(desktop?.joined(separator: " ") ?? "not configured")")
        print("resources: \(resources.map(\.path).joined(separator: ", "))")
        print("X resource database: \(xResourceDatabase == nil ? "unavailable" : "loaded")")
        print("window manager ready timeout: \(options.windowManagerTimeout)s")
        exit(0)
    }
    exit(try SessionSupervisor().run(windowManager: selectedWM, panel: panel, desktop: desktop,
                                     readyTimeout: options.windowManagerTimeout))
} catch {
    FileHandle.standardError.write(Data("dtsession-swift: \(error)\n\(usage)\n".utf8))
    exit(2)
}
