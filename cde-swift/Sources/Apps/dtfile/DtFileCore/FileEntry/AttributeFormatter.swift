import CDEText
import Foundation

public enum AttributeFormatter {
    public static func modeString(_ e: FileEntry) -> String {
        var s = e.isSymlink ? "l" : (e.isDirectory ? "d" : "-")
        let m = Int(e.mode)
        let bits: [(Int, Character)] = [(0o400, "r"), (0o200, "w"), (0o100, "x"),
                                        (0o040, "r"), (0o020, "w"), (0o010, "x"),
                                        (0o004, "r"), (0o002, "w"), (0o001, "x")]
        for (mask, ch) in bits { s.append(m & mask != 0 ? ch : "-") }
        var chars = Array(s)
        if m & 0o4000 != 0 { chars[3] = m & 0o100 != 0 ? "s" : "S" }
        if m & 0o2000 != 0 { chars[6] = m & 0o010 != 0 ? "s" : "S" }
        if m & 0o1000 != 0 { chars[9] = m & 0o001 != 0 ? "t" : "T" }
        return String(chars)
    }

    public static func line(_ e: FileEntry, now: Date = Date()) -> String {
        // като ls: скорошни файлове с час, по-стари с година
        let format = abs(now.timeIntervalSince(e.modified)) < 180 * 86400 ? "%b %d %H:%M" : "%b %d  %Y"
        var name = e.name
        if let t = e.linkTarget { name += " -> \(t)" }
        return "\(modeString(e)) \(e.owner) \(e.group) \(e.size) \(TimeText.string(e.modified.timeIntervalSince1970, format)) \(name)"
    }
}
