// X resources for the colour server: the database Xt would give a client
// (`XtDatabase`), and `_DtAddToResource`, which merges lines into the
// RESOURCE_MANAGER property of the root window.

import DtsessionX11
import Foundation

final class XResourceDatabase {
    private var db: XrmDatabase?

    /// RESOURCE_MANAGER (else ~/.Xdefaults), the screen's resources, then
    /// XENVIRONMENT (else ~/.Xdefaults-<host>), as Xt merges them.
    init(display: OpaquePointer, screen: Int32 = 0) {
        XrmInitialize()
        let home = userHomeDirectory().path
        if let text = XResourceManagerString(display) {
            db = XrmGetStringDatabase(text)
        } else {
            db = XrmGetFileDatabase(home + "/.Xdefaults")
        }
        if let screenPointer = XScreenOfDisplay(display, screen), let text = XScreenResourceString(screenPointer) {
            merge(XrmGetStringDatabase(text))
            XFree(text)
        }
        let environment = ProcessInfo.processInfo.environment["XENVIRONMENT"]
            ?? home + "/.Xdefaults-" + ProcessInfo.processInfo.hostName
        merge(XrmGetFileDatabase(environment))
    }

    deinit { if let db { XrmDestroyDatabase(db) } }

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

/// `_DtAddToResource`: every "spec: value" line replaces an entry with the
/// same spec in RESOURCE_MANAGER or is appended.
func addToResourceManager(_ display: OpaquePointer, _ lines: String) {
    func key(_ line: Substring) -> String? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let spec = line[..<colon].filter { !$0.isWhitespace }
        return spec.isEmpty || spec.hasPrefix("!") ? nil : spec
    }
    let root = XDefaultRootWindow(display)
    let property = XInternAtom(display, "RESOURCE_MANAGER", 0)
    let xaString = Atom(31) // XA_STRING
    XGrabServer(display)
    defer {
        XUngrabServer(display)
        XFlush(display)
    }
    var current = ""
    var actualType = Atom(0), format: Int32 = 0
    var count: UInt = 0, after: UInt = 0
    var data: UnsafeMutablePointer<UInt8>?
    if XGetWindowProperty(display, root, property, 0, 0x7fff_ffff, 0, xaString, &actualType, &format,
                          &count, &after, &data) == Success, let data {
        current = String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        XFree(data)
    }
    var entries = current.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    for line in lines.split(separator: "\n") {
        guard let spec = key(line), let colon = line.firstIndex(of: ":") else { continue }
        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        let entry = "\(spec):\t\(value)"
        if let index = entries.firstIndex(where: { key(Substring($0)) == spec }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
    }
    let bytes = Array((entries.joined(separator: "\n") + "\n").utf8)
    bytes.withUnsafeBufferPointer {
        _ = XChangeProperty(display, root, property, xaString, 8, PropModeReplace, $0.baseAddress, Int32($0.count))
    }
}
