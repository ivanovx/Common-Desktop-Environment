// Потребителите в списъка на екрана за вход.

import CDEText
import DtLoginCore
import Foundation
import MotifScreen
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

enum UserDirectory {
    static let maximum = 64

    /// UID_MIN и UID_MAX от /etc/login.defs.
    static func uidRange(_ loginDefinitions: String) -> ClosedRange<UInt32> {
        var low: UInt32 = 1000, high: UInt32 = 60000
        for line in loginDefinitions.split(separator: "\n") {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard words.count >= 2, let value = UInt32(words[1]) else { continue }
            if words[0] == "UID_MIN" { low = value } else if words[0] == "UID_MAX" { high = value }
        }
        return low...max(low, high)
    }

    /// Хората по азбучен ред, после root; служебните потребители ги няма.
    static func select(_ entries: [PasswdEntry], range: ClosedRange<UInt32>) -> [PasswdEntry] {
        var seen = Set<String>()
        let usable = entries.filter { entry in
            let shell = entry.shell.split(separator: "/").last ?? ""
            return shell != "nologin" && shell != "false" && seen.insert(entry.name).inserted
        }
        let people = usable.filter { range.contains($0.uid) }
            .sorted { NameOrder.precedes($0.name, $1.name) }
        return Array(people.prefix(maximum)) + usable.filter { $0.uid == 0 }.prefix(1)
    }

    static func all() -> [LoginUser] {
        var entries: [PasswdEntry] = []
        setpwent()
        while let p = getpwent(), entries.count < 10_000 {
            func text(_ s: UnsafeMutablePointer<CChar>?) -> String { s.map { String(cString: $0) } ?? "" }
            entries.append(PasswdEntry(name: text(p.pointee.pw_name), passwd: "", uid: p.pointee.pw_uid,
                                       gid: p.pointee.pw_gid, dir: text(p.pointee.pw_dir), shell: text(p.pointee.pw_shell)))
        }
        endpwent()
        let definitions = FileManager.default.contents(atPath: "/etc/login.defs").map { String(decoding: $0, as: UTF8.self) }
        return select(entries, range: uidRange(definitions ?? "")).map { entry in
            LoginUser(name: entry.name, isRoot: entry.uid == 0, picture: UserPicture.load(name: entry.name, home: entry.dir))
        }
    }
}
