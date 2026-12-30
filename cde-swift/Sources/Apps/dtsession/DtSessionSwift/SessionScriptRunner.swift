import CDEFreedesktop
import CDEWork
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

final class SessionScriptRunner {
    private let lock = Lock()
    private var didRunExit = false
    private var sessionManager: String?
    private var explicitPaths: [String: String] = [:]

    /// sessionetc and sessionexit of the restored session.
    func setPaths(etc: String, exit: String) {
        lock.withLock { explicitPaths = ["sessionetc": etc, "sessionexit": exit] }
    }

    func setSessionManager(_ value: String) {
        lock.withLock { sessionManager = value }
    }

    func runExitOnce() {
        let isFirst = lock.withLock {
            defer { didRunExit = true }
            return !didRunExit
        }
        guard isFirst else { return }
        // What still runs after the session is ended with it.
        run("sessionexit")?.wait(10)
    }

    @discardableResult
    func run(_ name: String) -> SessionChild? {
        let home = userHomeDirectory()
        let session = ProcessInfo.processInfo.environment["DTSESSION_SESSION"] ?? "current"
        let root = home.appendingPathComponent(".dt/sessions", isDirectory: true)
        let paths = [session, "current", "home"].reduce(into: [String]()) { result, item in
            let path = root.appendingPathComponent(item, isDirectory: true)
                .appendingPathComponent(name).path
            if !result.contains(path) { result.append(path) }
        }
        let (explicit, manager) = lock.withLock { (explicitPaths[name], sessionManager) }
        let candidates = explicit.map { [$0] } ?? paths
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }

        var environment = ProcessInfo.processInfo.environment
        if let manager { environment["SESSION_MANAGER"] = manager }
        guard let script = SessionChild(name: name, path: path, arguments: [name], environment: environment) else {
            fputs("dtsession-swift: could not start \(name) at \(path)\n", stderr)
            return nil
        }
        print("dtsession-swift: started \(name): \(path)")
        return script
    }
}
