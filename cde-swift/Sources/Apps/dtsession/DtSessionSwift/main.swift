import CX11
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Line by line even into a pipe or a log file, so the messages keep their
// order against the clients' stderr.
setvbuf(stdout, nil, _IOLBF, 0)
do {
    let options = try parseArguments(Array(CommandLine.arguments.dropFirst()))
    if options.help { print(usage); exit(0) }
    if let display = options.display { setenv("DISPLAY", display, 1) }

    if !options.dryRun { SessionGuardian.start() }
    // Windows of other programs may go away at any moment, most of all
    // while the session ends: that must not end the session manager.
    XSetErrorHandler { _, _ in 0 }
    LocaleEnvironment.apply()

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

    let plan = try StartupPlan(options)
    if options.dryRun {
        print(plan.description)
        exit(0)
    }
    let supervisor = SessionSupervisor(session: sessionManager)
    let status = try supervisor.run(windowManager: plan.windowManager, panel: plan.panel, desktop: plan.desktop,
                                    readyTimeout: plan.windowManagerTimeout)
    withExtendedLifetime(supervisor) { exit(status) }
} catch {
    FileHandle.standardError.write(Data("dtsession-swift: \(error)\n\(usage)\n".utf8))
    exit(2)
}
