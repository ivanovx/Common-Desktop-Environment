import CDEVersion
import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Dispatch
import Foundation
#if canImport(Glibc)
import Glibc
#endif

private func displayScreenCount(_ name: String?) -> Int32? {
    let display: OpaquePointer?
    if let name {
        display = name.withCString { XOpenDisplay($0) }
    } else {
        display = XOpenDisplay(nil)
    }
    guard let display else { return nil }
    defer { XCloseDisplay(display) }
    return XScreenCount(display)
}

do {
    let executableName = URL(fileURLWithPath: CommandLine.arguments.first ?? "dtwm").lastPathComponent
    let applicationIdentity = ["mwm", "mwm-swift"].contains(executableName) ? "mwm" : "dtwm"
    let options = try WMCommandLineOptions.parse(
        Array(CommandLine.arguments.dropFirst()),
        applicationIdentity: applicationIdentity
    )
    if options.showHelp {
        print("""
        \(applicationIdentity) - Swift/Cairo Motif window manager

        Usage: \(applicationIdentity) [-display NAME] [-name INSTANCE] [-multiscreen | -screens NAME ...]
                   [-xrm RESOURCE] [-bg COLOR] [-fg COLOR] [-geometry GEOMETRY]
                   [-bd COLOR] [-bw PIXELS] [-fn FONT] [-iconic] [-rv | +rv]
                   [-synchronous | +synchronous] [-xnllanguage LOCALE]
                   [-selectionTimeout MS] [-help] [-version]
        """)
    } else if options.showVersion {
        // Keep the string from clients/mwm/version.c for scripts and
        // diagnostics that identify the historical mwm release.
        print("Motif mwm 2.3.4 Release.")
        print("\(CDEVersion.title), \(CDEVersion.author)")
    } else {
        StartupLocale.configure(language: options.language)
        guard XInitThreads() != 0 else {
            throw WMCommandLineError("cannot initialize Xlib thread support")
        }
        guard let count = displayScreenCount(options.displayName) else {
            let displayText = options.displayName ?? ProcessInfo.processInfo.environment["DISPLAY"] ?? "(unset)"
            throw WMCommandLineError("cannot open X display \(displayText)")
        }
        let screens: [Int32]
        if let requested = options.screens {
            guard requested.allSatisfy({ $0 >= 0 && $0 < count }) else {
                throw WMCommandLineError("screen number out of range (display has \(count) screens)")
            }
            guard Set(requested).count == requested.count else {
                throw WMCommandLineError("duplicate screen number in --screens")
            }
            screens = requested
        } else if options.multiScreen {
            screens = Array(0..<count)
        } else {
            screens = [nil].compactMap { _ in XDefaultScreenOfDisplayName(options.displayName) }
        }
        if screens.count == 1 {
            let manager = try WindowManager(
                displayName: options.displayName,
                screenNumber: screens[0],
                screenName: options.screenNames.flatMap {
                    $0.indices.contains(Int(screens[0])) ? $0[Int(screens[0])] : $0.first
                },
                commandLineResources: options.commandLineResources.joined(separator: "\n"),
                applicationName: options.instanceName,
                applicationIdentity: applicationIdentity,
                synchronous: options.synchronous,
                language: options.language
            )
            try manager.prepare()
            let signalCoordinator = SignalCoordinator(managers: [manager])
            let processControl = ProcessControl(managers: [manager])
            manager.onQuitRequested = { processControl.requestQuit() }
            manager.onRestartRequested = { processControl.requestRestart() }
            try withExtendedLifetime(signalCoordinator) {
                try withExtendedLifetime(processControl) { try manager.run() }
            }
            if processControl.restartRequested { try processControl.restartProcess() }
        } else {
            let managers = try screens.map { screen in
                let manager = try WindowManager(
                    displayName: options.displayName,
                    screenNumber: screen,
                    screenName: options.screenNames.flatMap {
                        $0.indices.contains(Int(screen)) ? $0[Int(screen)] : $0.first
                    },
                    multiScreen: true,
                    commandLineResources: options.commandLineResources.joined(separator: "\n"),
                    applicationName: options.instanceName,
                    applicationIdentity: applicationIdentity,
                    synchronous: options.synchronous,
                    language: options.language
                )
                try manager.prepare()
                return (screen, manager)
            }
            let group = DispatchGroup()
            let queue = DispatchQueue(label: "dtwm.screens", attributes: .concurrent)
            let failures = Locked<[String]>([])
            let signalCoordinator = SignalCoordinator(managers: managers.map { $0.1 })
            let processControl = ProcessControl(managers: managers.map { $0.1 })
            for (_, manager) in managers {
                manager.onQuitRequested = { processControl.requestQuit() }
                manager.onRestartRequested = { processControl.requestRestart() }
            }
            for (screen, manager) in managers {
                group.enter()
                queue.async {
                    defer { group.leave() }
                    do {
                        try manager.run()
                    } catch {
                        failures.withLock { $0.append("screen \(screen): \(error)") }
                        // A multi-screen WM is one session. Leaving the other
                        // screen loops running after one display/screen fails
                        // would keep the process half-alive and block restart.
                        processControl.requestQuit()
                    }
                }
            }
            group.wait()
            withExtendedLifetime(signalCoordinator) {}
            withExtendedLifetime(processControl) {}
            if let failure = failures.value.first {
            throw WMCommandLineError(failure)
            }
            if processControl.restartRequested { try processControl.restartProcess() }
        }
    }
} catch {
    let executableName = URL(fileURLWithPath: CommandLine.arguments.first ?? "dtwm").lastPathComponent
    FileHandle.standardError.write(Data("\(executableName): \(error)\n".utf8))
    exit(1)
}

private enum StartupLocale {
    static func configure(language: String? = nil) {
        // Equivalent to setlocale(LC_ALL, "") plus Xt's default language
        // procedure. Force the environment lookup before any CDE resources
        // or translated menu strings are loaded.
        if let language {
            _ = language.withCString { setlocale(LC_ALL, $0) }
            _ = language.withCString { setlocale(LC_MESSAGES, $0) }
        } else {
            _ = "".withCString { setlocale(LC_ALL, $0) }
            _ = "".withCString { setlocale(LC_MESSAGES, $0) }
        }
        configureXtLanguage()
    }
}

private final class SignalCoordinator {
    private let sources: [DispatchSourceSignal]
    private let childSource: DispatchSourceSignal

    init(managers: [WindowManager]) {
        let signals = [SIGINT, SIGTERM, SIGHUP, SIGQUIT]
        for signalNumber in signals {
            _ = signal(signalNumber, SIG_IGN)
        }
        sources = signals.map { signalNumber in
            let source = DispatchSource.makeSignalSource(
                signal: signalNumber,
                queue: DispatchQueue.global(qos: .userInitiated)
            )
            source.setEventHandler {
                managers.forEach { $0.requestSignalShutdown() }
            }
            source.resume()
            return source
        }
        // WmSignal.c reaps inherited children on SIGCHLD. Keep this separate
        // from the termination signals so each process exit is collected
        // without blocking the X11 event loop.
        childSource = DispatchSource.makeSignalSource(
            signal: SIGCHLD,
            queue: DispatchQueue.global(qos: .utility)
        )
        childSource.setEventHandler {
            var status: Int32 = 0
            while waitpid(-1, &status, WNOHANG) > 0 {}
        }
        childSource.resume()
    }
}

private final class ProcessControl {
    private let shutdownRequests: [() -> Void]
    private let lock = NSLock()
    private var restart = false

    init(managers: [WindowManager]) {
        shutdownRequests = managers.map { manager in
            { [weak manager] in manager?.requestSignalShutdown() }
        }
    }

    var restartRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return restart
    }

    func requestQuit() {
        shutdownRequests.forEach { $0() }
    }

    func requestRestart() {
        lock.lock()
        restart = true
        lock.unlock()
        requestQuit()
    }

    func restartProcess() throws {
        guard let executable = CommandLine.arguments.first else {
            throw WMCommandLineError("cannot determine executable for restart")
        }
        let arguments = [executable] + Array(CommandLine.arguments.dropFirst())
        var argv = arguments.map { strdup($0) }
        argv.append(nil)
        let status = argv.withUnsafeMutableBufferPointer { buffer -> Int32 in
            guard let base = buffer.baseAddress, let program = base[0] else { return -1 }
            return execvp(program, base)
        }
        let message = String(cString: strerror(errno))
        for argument in argv { if let argument { free(argument) } }
        throw WMCommandLineError("cannot restart \(executable): \(message) (exec status \(status))")
    }
}

private func XDefaultScreenOfDisplayName(_ name: String?) -> Int32 {
    let display: OpaquePointer?
    if let name {
        display = name.withCString { XOpenDisplay($0) }
    } else {
        display = XOpenDisplay(nil)
    }
    guard let display else { return 0 }
    defer { XCloseDisplay(display) }
    return XDefaultScreen(display)
}

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) { storage = value }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func withLock(_ body: (inout Value) -> Void) {
        lock.lock()
        body(&storage)
        lock.unlock()
    }
}
