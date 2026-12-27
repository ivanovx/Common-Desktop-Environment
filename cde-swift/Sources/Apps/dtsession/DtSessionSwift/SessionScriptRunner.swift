import CDEFreedesktop
import CDEWork
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

final class SessionScriptRunner {
    let lock = NSLock()
    private var didRunExit = false
    private var runningScripts: [Process] = []
    var sessionManager: String?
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
