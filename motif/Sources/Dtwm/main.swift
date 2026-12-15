import CX11
import Dispatch
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

private struct Options {
    var displayName: String?
    var showHelp = false
    var showVersion = false
    var multiScreen = false
    var screens: [Int32]?
    var screenNames: [String]?
    var instanceName: String?
    var commandLineResources: [String] = []
    var synchronous = false

    static func parse(_ arguments: [String], applicationIdentity: String) throws -> Options {
        var options = Options()
        var index = 0
        while index < arguments.count {
            switch arguments[index] {
            case "--display", "-display":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.message("--display requires an X11 display name")
                }
                options.displayName = arguments[index]
            case "--multiscreen", "-multiscreen":
                options.multiScreen = true
            case "--screens":
                index += 1
                var values: [Int32] = []
                while index < arguments.count, !arguments[index].hasPrefix("-"),
                      let screen = Int32(arguments[index]) {
                    values.append(screen)
                    index += 1
                }
                guard !values.isEmpty else {
                    throw CLIError.message("--screens requires one or more screen numbers")
                }
                options.screens = values
                index -= 1
            case "-screens":
                index += 1
                var names: [String] = []
                while index < arguments.count, !arguments[index].hasPrefix("-") {
                    names.append(arguments[index])
                    index += 1
                }
                guard !names.isEmpty else {
                    throw CLIError.message("-screens requires one or more screen names")
                }
                options.screenNames = names
                options.multiScreen = true
                index -= 1
            case "-h", "--help", "-help":
                options.showHelp = true
            case "-version", "--version":
                options.showVersion = true
            case "-name":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.message("-name requires an application instance name")
                }
                options.instanceName = arguments[index]
            case "-xrm":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.message("-xrm requires a resource specification")
                }
                options.commandLineResources.append(arguments[index])
            case "-bg", "-background", "-fg", "-foreground":
                let option = arguments[index]
                index += 1
                guard index < arguments.count else {
                    throw CLIError.message("\(option) requires a value")
                }
                let resource = option == "-bg" || option == "-background" ? "background" : "foreground"
                options.commandLineResources.append("\(applicationIdentity)*\(resource): \(arguments[index])")
            case "-synchronous":
                options.synchronous = true
            case "-iconic", "-rv", "-reverse", "+rv":
                break
            case "-geometry", "-bd", "-bordercolor", "-bw", "-borderwidth",
                 "-fn", "-font", "-xnllanguage", "-selectionTimeout":
                let option = arguments[index]
                index += 1
                guard index < arguments.count else {
                    throw CLIError.message("\(option) requires a value")
                }
            default:
                throw CLIError.message("unknown option: \(arguments[index])")
            }
            index += 1
        }
        return options
    }
}

private enum CLIError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        if case .message(let value) = self { return value }
        return "invalid command line"
    }
}

private func displayScreenCount(_ name: String?) -> Int32 {
    let display = name == nil ? XOpenDisplay(nil) : name!.withCString { XOpenDisplay($0) }
    guard let display else { return 1 }
    defer { XCloseDisplay(display) }
    return XScreenCount(display)
}

do {
    StartupLocale.configure()
    let executableName = URL(fileURLWithPath: CommandLine.arguments.first ?? "dtwm").lastPathComponent
    let applicationIdentity = ["mwm", "mwm-swift"].contains(executableName) ? "mwm" : "dtwm"
    let options = try Options.parse(
        Array(CommandLine.arguments.dropFirst()),
        applicationIdentity: applicationIdentity
    )
    if options.showHelp {
        print("""
        \(applicationIdentity) - Swift/Cairo Motif window manager

        Usage: \(applicationIdentity) [-display NAME] [-name INSTANCE] [-multiscreen | -screens NAME ...]
                   [--screens N ...] [-xrm RESOURCE] [-bg COLOR] [-fg COLOR]
                   [-synchronous] [-version]
        """)
    } else if options.showVersion {
        // Keep the string from clients/mwm/version.c for scripts and
        // diagnostics that identify the historical mwm release.
        print("Motif mwm 2.3.4 Release.")
    } else {
        guard XInitThreads() != 0 else {
            throw CLIError.message("cannot initialize Xlib thread support")
        }
        let count = displayScreenCount(options.displayName)
        let screens: [Int32]
        if let requested = options.screens {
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
                    $0.indices.contains(Int(screens[0])) ? $0[Int(screens[0])] : nil
                },
                commandLineResources: options.commandLineResources.joined(separator: "\n"),
                applicationName: options.instanceName,
                applicationIdentity: applicationIdentity,
                synchronous: options.synchronous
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
                        $0.indices.contains(Int(screen)) ? $0[Int(screen)] : nil
                    },
                    multiScreen: true,
                    commandLineResources: options.commandLineResources.joined(separator: "\n"),
                    applicationName: options.instanceName,
                    applicationIdentity: applicationIdentity,
                    synchronous: options.synchronous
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
                    }
                }
            }
            group.wait()
            withExtendedLifetime(signalCoordinator) {}
            withExtendedLifetime(processControl) {}
            if let failure = failures.value.first {
                throw CLIError.message(failure)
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
    static func configure() {
        // Equivalent to setlocale(LC_ALL, "") plus Xt's default language
        // procedure. Force the environment lookup before any CDE resources
        // or translated menu strings are loaded.
        _ = "".withCString { setlocale(LC_ALL, $0) }
        _ = "".withCString { setlocale(LC_MESSAGES, $0) }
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
            throw CLIError.message("cannot determine executable for restart")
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
        throw CLIError.message("cannot restart \(executable): \(message) (exec status \(status))")
    }
}

private func XDefaultScreenOfDisplayName(_ name: String?) -> Int32 {
    let display = name == nil ? XOpenDisplay(nil) : name!.withCString { XOpenDisplay($0) }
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
