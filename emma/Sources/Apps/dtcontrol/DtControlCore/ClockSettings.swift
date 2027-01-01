import DtPanelCore
import Foundation

/// The time zone and the clock of the computer: what they are, and the
/// commands of root that change them.
public enum ClockSettings {
    public static let zoneFolder = "/usr/share/zoneinfo"

    /// The zones of zone1970.tab and zone.tab, and UTC.
    public static func zones(folder: String = zoneFolder) -> [String] {
        var found: Set<String> = ["UTC"]
        for name in ["zone1970.tab", "zone.tab"] {
            guard let text = try? String(contentsOfFile: folder + "/" + name, encoding: .utf8) else { continue }
            found.formUnion(zones(table: text))
        }
        return found.sorted()
    }

    /// "BG\t+4241+02319\tEurope/Sofia\tcomment"
    static func zones(table: String) -> [String] {
        table.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            return line.hasPrefix("#") || fields.count < 3 ? nil : String(fields[2])
        }
    }

    /// The zone of the computer: /etc/localtime is a link, or a copy whose
    /// name is kept in another file.
    public static func zone(root: String = "") -> String? {
        if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: root + "/etc/localtime"),
           let range = target.range(of: "zoneinfo/") {
            return String(target[range.upperBound...])
        }
        return ["/var/db/zoneinfo", "/etc/timezone"].lazy
            .compactMap { try? String(contentsOfFile: root + $0, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    private static var hasTimedate: Bool { CommandFinder.find("timedatectl") != nil }

    public static func setZone(_ zone: String, timedate: Bool? = nil) -> [String] {
        if timedate ?? hasTimedate { return ["timedatectl", "set-timezone", zone] }
        return ["/bin/sh", "-c", """
            ln -sf "\(zoneFolder)/$1" /etc/localtime
            if [ "$(uname -s)" = FreeBSD ]; then echo "$1" > /var/db/zoneinfo; elif [ -f /etc/timezone ]; then echo "$1" > /etc/timezone; fi
            """, "sh", zone]
    }

    /// Asks whether the clock follows the time servers; nil when nothing on
    /// this computer can tell.
    public static var automaticQuery: [String]? {
        if hasTimedate { return ["timedatectl", "show", "-p", "NTP", "--value"] }
        #if os(FreeBSD)
        return ["sysrc", "-n", "ntpd_enable"]
        #else
        return nil
        #endif
    }

    public static func isAutomatic(_ output: String) -> Bool {
        output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "yes"
    }

    public static func setAutomatic(_ on: Bool, timedate: Bool? = nil) -> [String] {
        if timedate ?? hasTimedate { return ["timedatectl", "set-ntp", on ? "true" : "false"] }
        return ["/bin/sh", "-c", on ? "sysrc ntpd_enable=YES ntpd_sync_on_start=YES && service ntpd restart"
                    : "service ntpd onestop; sysrc ntpd_enable=NO"]
    }

    /// Nil unless `date` is "2026-12-31" and `time` "23:59" or "23:59:30".
    public static func setTime(date: String, time: String, timedate: Bool? = nil) -> [String]? {
        func numbers(_ text: String, _ separator: Character) -> [Int]? {
            let parts = text.trimmingCharacters(in: .whitespaces).split(separator: separator, omittingEmptySubsequences: false)
            let numbers = parts.compactMap { part in part.allSatisfy(\.isASCII) && part.count <= 4 ? UInt(part).map(Int.init) : nil }
            return numbers.count == parts.count ? numbers : nil
        }
        guard let day = numbers(date, "-"), day.count == 3, var clock = numbers(time, ":"), 2...3 ~= clock.count else { return nil }
        if clock.count == 2 { clock.append(0) }
        guard 1970...2099 ~= day[0], 1...12 ~= day[1], 1...days(day[1], of: day[0]) ~= day[2],
              0...23 ~= clock[0], 0...59 ~= clock[1], 0...59 ~= clock[2] else { return nil }
        let two = { (value: Int) in value < 10 ? "0\(value)" : "\(value)" }
        let text = "\(day[0])-\(two(day[1]))-\(two(day[2])) " + clock.map(two).joined(separator: ":")
        // The clock can be set only while it does not follow the servers.
        if timedate ?? hasTimedate {
            return ["/bin/sh", "-c", "timedatectl set-ntp false; timedatectl set-time \"$1\"", "sh", text]
        }
        #if os(FreeBSD)
        return ["date", "\(day[0])" + ([day[1], day[2], clock[0], clock[1]].map(two).joined()) + "." + two(clock[2])]
        #else
        return ["date", "-s", text]
        #endif
    }

    private static func days(_ month: Int, of year: Int) -> Int {
        if month == 2 { return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28 }
        return [4, 6, 9, 11].contains(month) ? 30 : 31
    }
}
