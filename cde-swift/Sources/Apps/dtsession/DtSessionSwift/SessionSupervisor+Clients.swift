import CDEFreedesktop
import CDEWork
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

extension SessionSupervisor {
    /// Starts the clients of the restored session. The window manager,
    /// the panel and the desktop are started by the supervisor itself.
    func restoreClients(_ clients: [ClientLaunch], excluding runningCommands: [String]) {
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
            launchOptional(SessionProgram(name: "restored client \(executableName)", command: client.arguments,
                                          workingDirectory: client.workingDirectory, clientID: client.clientID,
                                          environment: client.environment))
        }
    }

    /// The programs of the XDG autostart directories: update notifiers,
    /// policy agents, network applets. Those that a restored session has
    /// started already see to being single themselves.
    func startAutostartEntries() {
        let environment = ProcessInfo.processInfo.environment
        let desktops = (environment["XDG_CURRENT_DESKTOP"] ?? "CDE").split(separator: ":").map(String.init)
        for entry in Autostart.entries(directories: BaseDirectories(environment: environment).configuration,
                                       desktops: desktops, path: environment["PATH"])
        // The session bus starts the accessibility bus when a program asks
        // for it; until then its two processes would only take memory.
        where entry.id != "at-spi-dbus-bus.desktop" {
            var command = entry.arguments()
            if entry.runsInTerminal { command = ["dtterm", "-e"] + command }
            launchOptional(SessionProgram(name: "autostart \(entry.id)", command: command, workingDirectory: entry.value("Path")))
        }
    }

    /// The DiscardCommand properties of a backup that is removed; they run
    /// detached, as in C, and are not supervised.
    func runDiscardCommands(_ database: String) {
        for command in SessionManager.discardCommands(in: database) {
            guard let executable = command.arguments.first, let resolved = ShortCommand.find(executable) else { continue }
            guard SessionChild(name: "DiscardCommand", path: resolved, arguments: Array(command.arguments.dropFirst()),
                               environment: ProcessInfo.processInfo.environment, directory: command.workingDirectory) != nil else {
                fputs("dtsession-swift: the DiscardCommand of \(executable) failed\n", stderr)
                continue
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

    /// Starts what the session can do without.
    func launchOptional(_ program: SessionProgram) {
        do {
            try launch(program)
        } catch {
            fputs("dtsession-swift: could not start \(program.name): \(error)\n", stderr)
        }
    }

    @discardableResult
    func launch(_ program: SessionProgram) throws -> SessionChild {
        let name = program.name
        guard let executable = program.command.first, let resolved = ShortCommand.find(executable) else {
            throw SessionError.missingExecutable(program.command.first ?? "")
        }
        let arguments = Array(program.command.dropFirst())
        var isDirectory = ObjCBool(false)
        let directory = program.workingDirectory.flatMap {
            FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory) && isDirectory.boolValue ? $0 : nil
        }
        let environment = environment(of: program)
        // A program that ends at once waits here until it is in `children`.
        exitLock.lock()
        defer { exitLock.unlock() }
        guard !isStopping else { throw SessionError.usage("session is already shutting down") }
        if program.endsSession { childExitGroup.enter() }
        let child = SessionChild(name: name, path: resolved, arguments: arguments, environment: environment,
                                 directory: directory) { [weak self] in self?.ended(program, $0, $1) }
        guard let child else {
            if program.endsSession { childExitGroup.leave() }
            throw SessionError.missingExecutable(resolved)
        }
        children.append(child)
        print("dtsession-swift: started \(name): \(([resolved] + arguments).joined(separator: " "))")
        return child
    }

    private func environment(of program: SessionProgram) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for entry in program.environment {
            guard let separator = entry.firstIndex(of: "=") else { continue }
            let key = String(entry[..<separator])
            guard !key.isEmpty, key != "DISPLAY", key != "SESSION_MANAGER", key != "SM_CLIENT_ID" else { continue }
            environment[key] = String(entry[entry.index(after: separator)...])
        }
        if let sessionManager = xsmpServer?.networkIDs { environment["SESSION_MANAGER"] = sessionManager }
        if let clientID = program.clientID { environment["SM_CLIENT_ID"] = clientID }
        return environment
    }

    private func ended(_ program: SessionProgram, _ child: SessionChild, _ status: Int32) {
        exitLock.withLock {
            children.removeAll { $0 === child }
            if program.endsSession { windowManagerStatus = status }
        }
        // `waitForWindowManagerReady` looks whether it still runs.
        readyCondition.withLock { readyCondition.broadcast() }
        print("dtsession-swift: \(program.name) exited (\(status))")
        program.ended(status)
        guard program.endsSession else { return }
        // A window manager exiting on its own must not be interpreted as
        // the user's logout request. Explicit session shutdown sets
        // isFinishing before stopping the WM, so every other WM exit can
        // take the supervised restart path regardless of exit status.
        if !restartWindowManager(after: status) { finishSession() }
        childExitGroup.leave()
    }
}
