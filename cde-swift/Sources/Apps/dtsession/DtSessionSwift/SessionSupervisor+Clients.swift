import CDEFreedesktop
import CDEWork
import Dispatch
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
    func runDiscardCommands(_ database: String) {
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

    @discardableResult
    func launch(name: String, command: [String], endsSessionOnExit: Bool = true,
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
}
