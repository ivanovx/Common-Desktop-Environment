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

    fileprivate func mergeDatabase(_ other: XrmDatabase) { merge(other) }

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

/// The properties `_DtAddResString` merges into, both on screen 0's root.
struct ResourceProperties: OptionSet {
    let rawValue: Int
    /// RESOURCE_MANAGER.
    static let resourceManager = ResourceProperties(rawValue: 1)
    /// _DT_SM_PREFERENCES: what the session itself has added (dtstyle,
    /// the colour server); it is saved and merged again on reload.
    static let preferences = ResourceProperties(rawValue: 2)
}

/// Resource text as "tag:\tvalue" entries (`_DtGetEntries`).
struct ResourceEntries {
    private(set) var entries: [(tag: String, value: String)] = []

    init(_ text: String, sorted: Bool = true) {
        var index: [String: Int] = [:]
        for raw in Self.lines(text) {
            let line = Substring(raw)
            if line.hasPrefix("!") || line.hasPrefix("#") { continue }
            if line.allSatisfy({ $0 == " " || $0 == "\t" }) { continue }
            guard let colon = Self.firstUnescaped(":", in: line) else { break }
            let tag = line[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            var value = line[line.index(after: colon)...]
            while let first = value.first, first == " " || first == "\t" { value = value.dropFirst() }
            if let existing = index[tag] {
                entries[existing].value = String(value)
            } else {
                index[tag] = entries.count
                entries.append((tag, String(value)))
            }
        }
        if sorted { entries.sort { $0.tag.utf8.lexicographicallyPrecedes($1.tag.utf8) } }
    }

    /// Lines split at newlines that are not escaped; a last line without a
    /// newline is dropped, as in C.
    private static func lines(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var escaped = false
        for ch in text {
            if escaped { current.append(ch); escaped = false; continue }
            if ch == "\\" { current.append(ch); escaped = true; continue }
            if ch == "\n" { result.append(current); current = ""; continue }
            current.append(ch)
        }
        return result
    }

    private static func firstUnescaped(_ target: Character, in line: Substring) -> Substring.Index? {
        var i = line.startIndex
        while i < line.endIndex {
            if line[i] == "\\" {
                i = line.index(after: i)
                if i == line.endIndex { return nil }
            } else if line[i] == target {
                return i
            }
            i = line.index(after: i)
        }
        return nil
    }

    /// `_DtMergeEntries`: both sorted; new entries win.
    func merged(over old: ResourceEntries) -> String {
        var out = ""
        var n = 0, o = 0
        let new = entries, previous = old.entries
        func emit(_ e: (tag: String, value: String)) { out += e.tag + ":\t" + e.value + "\n" }
        while n < new.count && o < previous.count {
            let a = new[n].tag, b = previous[o].tag
            if b.utf8.lexicographicallyPrecedes(a.utf8) {
                emit(previous[o]); o += 1
            } else {
                emit(new[n]); n += 1
                if a == b { o += 1 }
            }
        }
        while n < new.count { emit(new[n]); n += 1 }
        while o < previous.count { emit(previous[o]); o += 1 }
        return out
    }
}

func resourcePropertyAtom(_ display: OpaquePointer, _ which: ResourceProperties) -> Atom {
    XInternAtom(display, which == .resourceManager ? "RESOURCE_MANAGER" : "_DT_SM_PREFERENCES", 0)
}

/// `_DtGetResString`.
func readResourceProperty(_ display: OpaquePointer, _ which: ResourceProperties) -> String {
    var actualType = Atom(0), format: Int32 = 0
    var count: UInt = 0, after: UInt = 0
    var data: UnsafeMutablePointer<UInt8>?
    guard XGetWindowProperty(display, XRootWindow(display, 0), resourcePropertyAtom(display, which), 0, 100_000_000, 0,
                             Atom(31), &actualType, &format, &count, &after, &data) == Success, let data else { return "" }
    defer { XFree(data) }
    return String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
}

/// `_DtAddResString`: merges "tag: value" lines into the properties.
func addResourceString(_ display: OpaquePointer, _ text: String, _ targets: ResourceProperties) {
    guard !text.isEmpty else { return }
    let new = ResourceEntries(text)
    for which in [ResourceProperties.resourceManager, .preferences] where targets.contains(which) {
        let old = ResourceEntries(readResourceProperty(display, which))
        var bytes = Array(new.merged(over: old).utf8)
        bytes.append(0) // the C buffer keeps its terminating NUL
        bytes.withUnsafeBufferPointer {
            _ = XChangeProperty(display, XRootWindow(display, 0), resourcePropertyAtom(display, which), Atom(31), 8,
                                PropModeReplace, $0.baseAddress, Int32($0.count))
        }
        XSync(display, 0)
    }
}

/// `_DtAddToResource`.
func addToResourceManager(_ display: OpaquePointer, _ lines: String) {
    addResourceString(display, lines, [.resourceManager, .preferences])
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
