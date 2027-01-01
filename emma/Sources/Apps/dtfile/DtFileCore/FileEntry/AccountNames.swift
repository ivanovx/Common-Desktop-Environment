import Foundation

/// The names of users and groups. The files of a folder have few owners, and
/// the system reads its account files again for every question.
struct AccountNames {
    private var users: [uid_t: String] = [:]
    private var groups: [gid_t: String] = [:]

    mutating func user(_ uid: uid_t) -> String {
        if let name = users[uid] { return name }
        let name = getpwuid(uid).map { String(cString: $0.pointee.pw_name) } ?? String(uid)
        users[uid] = name
        return name
    }

    mutating func group(_ gid: gid_t) -> String {
        if let name = groups[gid] { return name }
        let name = getgrgid(gid).map { String(cString: $0.pointee.gr_name) } ?? String(gid)
        groups[gid] = name
        return name
    }
}
