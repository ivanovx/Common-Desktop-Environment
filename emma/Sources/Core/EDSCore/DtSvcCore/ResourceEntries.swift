// The lines of RESOURCE_MANAGER and _DT_SM_PREFERENCES, and adding to them
// (DtSvc DtUtil2/AddToResource.c).

import Foundation

/// Resource text as "tag:\tvalue" entries (`_DtGetEntries`).
public struct ResourceEntries {
    public private(set) var entries: [(tag: String, value: String)] = []

    public init(_ text: String, sorted: Bool = true) {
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
    public func merged(over old: ResourceEntries) -> String {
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
