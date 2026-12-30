import DtSvcCore
import CX11
import Foundation

final class XResourceDatabase {
    private var db: XrmDatabase?

    /// RESOURCE_MANAGER (else ~/.Xdefaults), the screen's resources, then
    /// XENVIRONMENT (else ~/.Xdefaults-<host>), as Xt merges them.
    init(display: OpaquePointer, screen: Int32 = 0) {
        XrmInitialize()
        let home = userHomeDirectory().path
        // Not XResourceManagerString, which is as old as the connection:
        // the session loads its resources through xrdb after that.
        let text = readResourceProperty(display, .resourceManager)
        db = text.isEmpty ? XrmGetFileDatabase(home + "/.Xdefaults") : XrmGetStringDatabase(text)
        if let screenPointer = XScreenOfDisplay(display, screen), let text = XScreenResourceString(screenPointer) {
            merge(XrmGetStringDatabase(text))
            XFree(text)
        }
        let environment = ProcessInfo.processInfo.environment["XENVIRONMENT"]
            ?? home + "/.Xdefaults-" + ProcessInfo.processInfo.hostName
        merge(XrmGetFileDatabase(environment))
    }

    deinit { if let db { XrmDestroyDatabase(db) } }

    func mergeDatabase(_ other: XrmDatabase) { merge(other) }

    private func merge(_ other: XrmDatabase?) {
        guard let other else { return }
        XrmMergeDatabases(other, &db) // consumes `other`
    }

    func string(_ name: String, _ className: String) -> String? {
        guard let db else { return nil }
        var type: UnsafeMutablePointer<CChar>?
        var value = XrmValue()
        guard XrmGetResource(db, name, className, &type, &value) != 0, let addr = value.addr else { return nil }
        return String(cString: addr)
    }

    /// Xt's string to Boolean conversion.
    static func boolean(_ text: String) -> Bool? {
        switch text.lowercased() {
        case "true", "yes", "on", "1": return true
        case "false", "no", "off", "0": return false
        default: return nil
        }
    }
}

extension XResourceDatabase {
    /// Merges an Xrm file over the database (its entries win), as C merges
    /// dt.settings into the display's database. False when it cannot be read.
    @discardableResult
    func mergeFile(_ path: String) -> Bool {
        guard let other = XrmGetFileDatabase(path) else { return false }
        mergeDatabase(other)
        return true
    }
}
