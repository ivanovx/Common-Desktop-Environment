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

    static func parse(_ arguments: [String]) throws -> Options {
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
            case "--screens", "-screens":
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
            case "-h", "--help", "-help":
                options.showHelp = true
            case "-version", "--version":
                options.showVersion = true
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
    let options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
    if options.showHelp {
        print("""
        mwm - Swift/Cairo Motif window manager

        Usage: mwm [-display NAME] [-multiscreen | -screens N ...] [-version]
        """)
    } else if options.showVersion {
        print("Motif mwm 2.3.4 Release (Swift port)")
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
            let manager = try WindowManager(displayName: options.displayName, screenNumber: screens[0])
            try manager.prepare()
            let signalCoordinator = SignalCoordinator(managers: [manager])
            try withExtendedLifetime(signalCoordinator) {
                try manager.run()
            }
        } else {
            let managers = try screens.map { screen in
                let manager = try WindowManager(
                    displayName: options.displayName,
                    screenNumber: screen,
                    multiScreen: true
                )
                try manager.prepare()
                return (screen, manager)
            }
            let group = DispatchGroup()
            let queue = DispatchQueue(label: "dtwm.screens", attributes: .concurrent)
            let failures = Locked<[String]>([])
            let signalCoordinator = SignalCoordinator(managers: managers.map { $0.1 })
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
            if let failure = failures.value.first {
                throw CLIError.message(failure)
            }
        }
    }
} catch {
    FileHandle.standardError.write(Data("dtwm: \(error)\n".utf8))
    exit(1)
}

private final class SignalCoordinator {
    private let sources: [DispatchSourceSignal]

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
