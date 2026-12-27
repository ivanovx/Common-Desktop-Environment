import CDEVersion
import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import CDEWork
import Dispatch
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Nil when the display does not open.
private func askDisplay<Answer>(_ name: String?, _ question: (OpaquePointer) -> Answer) -> Answer? {
    guard let display = XOpenDisplay(name) else { return nil }
    defer { XCloseDisplay(display) }
    return question(display)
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
        guard let count = askDisplay(options.displayName, { XScreenCount($0) }) else {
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
            screens = [askDisplay(options.displayName) { XDefaultScreen($0) } ?? 0]
        }
        func preparedManager(of screen: Int32) throws -> WindowManager {
            let manager = try WindowManager(
                displayName: options.displayName,
                screenNumber: screen,
                screenName: options.screenNames.flatMap {
                    $0.indices.contains(Int(screen)) ? $0[Int(screen)] : $0.first
                },
                multiScreen: screens.count > 1,
                commandLineResources: options.commandLineResources.joined(separator: "\n"),
                applicationName: options.instanceName,
                applicationIdentity: applicationIdentity,
                synchronous: options.synchronous,
                language: options.language
            )
            try manager.prepare()
            return manager
        }

        if screens.count == 1 {
            let manager = try preparedManager(of: screens[0])
            let signalCoordinator = SignalCoordinator(managers: [manager])
            let processControl = ProcessControl(managers: [manager])
            manager.onQuitRequested = { processControl.requestQuit() }
            manager.onRestartRequested = { processControl.requestRestart() }
            try withExtendedLifetime(signalCoordinator) {
                try withExtendedLifetime(processControl) { try manager.run() }
            }
            if processControl.restartRequested { try processControl.restartProcess() }
        } else {
            let managers = try screens.map { ($0, try preparedManager(of: $0)) }
            let group = DispatchGroup()
            let failures = Locked<[String]>([])
            let signalCoordinator = SignalCoordinator(managers: managers.map { $0.1 })
            let processControl = ProcessControl(managers: managers.map { $0.1 })
            for (_, manager) in managers {
                manager.onQuitRequested = { processControl.requestQuit() }
                manager.onRestartRequested = { processControl.requestRestart() }
            }
            for (screen, manager) in managers {
                group.enter()
                BackgroundWork.dedicated(qos: .userInteractive) {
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
