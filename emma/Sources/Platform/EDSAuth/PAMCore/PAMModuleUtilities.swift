// pam_modutil_*: помощните функции, които модулите на Linux-PAM викат от libpam.
// Всяка функция от libpam, която модул ползва, трябва да е наша: истинската би
// разглобила чуждия pam_handle_t.

import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: потребители и групи

/// Вика някоя от getXXX_r с растящ буфер. Резултатът живее до pam_end.
private func lookUp<T>(_ handle: OpaquePointer?, _ type: T.Type,
                       _ call: (UnsafeMutablePointer<T>, UnsafeMutablePointer<CChar>, Int,
                                UnsafeMutablePointer<UnsafeMutablePointer<T>?>) -> Int32) -> UnsafeMutablePointer<T>? {
    var size = 1024
    while size <= 1 << 22 {
        let header = (MemoryLayout<T>.stride + 15) & ~15
        guard let memory = malloc(header + size) else { return nil }
        let entry = memory.bindMemory(to: T.self, capacity: 1)
        let text = (memory + header).bindMemory(to: CChar.self, capacity: size)
        var result: UnsafeMutablePointer<T>?
        let code = call(entry, text, size, &result)
        if code == 0, let result, let transaction = LiveTransactions.find(handle) {
            transaction.keep(memory)
            return result
        }
        free(memory)
        guard code == ERANGE else { return nil }
        size *= 4
    }
    return nil
}

@_cdecl("pam_modutil_getpwnam")
public func c_modutil_getpwnam(_ handle: OpaquePointer?, _ name: PAMCString?) -> UnsafeMutablePointer<passwd>? {
    name.flatMap { name in lookUp(handle, passwd.self) { getpwnam_r(name, $0, $1, $2, $3) } }
}

@_cdecl("pam_modutil_getpwuid")
public func c_modutil_getpwuid(_ handle: OpaquePointer?, _ uid: uid_t) -> UnsafeMutablePointer<passwd>? {
    lookUp(handle, passwd.self) { getpwuid_r(uid, $0, $1, $2, $3) }
}

@_cdecl("pam_modutil_getgrnam")
public func c_modutil_getgrnam(_ handle: OpaquePointer?, _ name: PAMCString?) -> UnsafeMutablePointer<group>? {
    name.flatMap { name in lookUp(handle, group.self) { getgrnam_r(name, $0, $1, $2, $3) } }
}

@_cdecl("pam_modutil_getgrgid")
public func c_modutil_getgrgid(_ handle: OpaquePointer?, _ gid: gid_t) -> UnsafeMutablePointer<group>? {
    lookUp(handle, group.self) { getgrgid_r(gid, $0, $1, $2, $3) }
}

@_cdecl("pam_modutil_getspnam")
public func c_modutil_getspnam(_ handle: OpaquePointer?, _ name: PAMCString?) -> UnsafeMutablePointer<spwd>? {
    name.flatMap { name in lookUp(handle, spwd.self) { getspnam_r(name, $0, $1, $2, $3) } }
}

private func isMember(_ user: UnsafeMutablePointer<passwd>?, _ group: UnsafeMutablePointer<group>?) -> Int32 {
    guard let user = user?.pointee, let name = user.pw_name, let group = group?.pointee else { return 0 }
    if user.pw_gid == group.gr_gid { return 1 }
    var member = group.gr_mem
    while let current = member?.pointee {
        if strcmp(current, name) == 0 { return 1 }
        member = member?.advanced(by: 1)
    }
    var count: Int32 = 64
    while true {
        var groups = [gid_t](repeating: 0, count: Int(count))
        let capacity = count
        if getgrouplist(name, user.pw_gid, &groups, &count) >= 0 {
            return groups.prefix(Int(count)).contains(group.gr_gid) ? 1 : 0
        }
        if count <= capacity { return 0 }
    }
}

@_cdecl("pam_modutil_user_in_group_nam_nam")
public func c_modutil_in_group_nn(_ handle: OpaquePointer?, _ user: PAMCString?, _ group: PAMCString?) -> Int32 {
    isMember(c_modutil_getpwnam(handle, user), c_modutil_getgrnam(handle, group))
}
@_cdecl("pam_modutil_user_in_group_nam_gid")
public func c_modutil_in_group_ng(_ handle: OpaquePointer?, _ user: PAMCString?, _ group: gid_t) -> Int32 {
    isMember(c_modutil_getpwnam(handle, user), c_modutil_getgrgid(handle, group))
}
@_cdecl("pam_modutil_user_in_group_uid_nam")
public func c_modutil_in_group_un(_ handle: OpaquePointer?, _ user: uid_t, _ group: PAMCString?) -> Int32 {
    isMember(c_modutil_getpwuid(handle, user), c_modutil_getgrnam(handle, group))
}
@_cdecl("pam_modutil_user_in_group_uid_gid")
public func c_modutil_in_group_ug(_ handle: OpaquePointer?, _ user: uid_t, _ group: gid_t) -> Int32 {
    isMember(c_modutil_getpwuid(handle, user), c_modutil_getgrgid(handle, group))
}

/// Кой е влязъл на терминала на процеса.
@_cdecl("pam_modutil_getlogin")
public func c_modutil_getlogin(_ handle: OpaquePointer?) -> PAMCString? {
    guard let transaction = LiveTransactions.find(handle) else { return nil }
    var name = [CChar](repeating: 0, count: 256)
    guard getlogin_r(&name, name.count) == 0, name[0] != 0, let copy = strdup(name) else { return nil }
    transaction.keep(copy)
    return UnsafePointer(copy)
}

/// Дали има ред за потребителя в passwd файла (без NSS).
@_cdecl("pam_modutil_check_user_in_passwd")
public func c_modutil_check_user(_ handle: OpaquePointer?, _ user: PAMCString?, _ file: PAMCString?) -> Int32 {
    guard let user = user.map({ String(cString: $0) }), !user.isEmpty else { return PAMStatus.serviceError.rawValue }
    if user.contains(":") { return PAMStatus.permissionDenied.rawValue }
    guard let text = readText(file.map { String(cString: $0) } ?? "/etc/passwd") else {
        return PAMStatus.serviceError.rawValue
    }
    let found = text.split(separator: "\n").contains { $0.hasPrefix(user + ":") }
    return (found ? PAMStatus.success : .permissionDenied).rawValue
}

/// Стойността на `key` във файл като /etc/login.defs; освобождава се с free().
@_cdecl("pam_modutil_search_key")
public func c_modutil_search_key(_ handle: OpaquePointer?, _ file: PAMCString?,
                                 _ key: PAMCString?) -> UnsafeMutablePointer<CChar>? {
    guard let file, let key, let text = readText(String(cString: file)) else { return nil }
    let wanted = String(cString: key)
    for line in text.split(separator: "\n") {
        let content = line.prefix { $0 != "#" }
        let name = content.drop { $0.isWhitespace }.prefix { !$0.isWhitespace && $0 != "=" }
        guard name.lowercased() == wanted.lowercased() else { continue }
        var value = content[name.endIndex...].drop { $0.isWhitespace || $0 == "=" }
        while value.last?.isWhitespace == true { value.removeLast() }
        return strdup(String(value))
    }
    return nil
}

// MARK: вход и изход

/// Чете точно `count` байта, ако няма край или грешка.
@_cdecl("pam_modutil_read")
public func c_modutil_read(_ fd: Int32, _ buffer: UnsafeMutablePointer<CChar>?, _ count: Int32) -> Int32 {
    var done = 0
    while done < Int(count), let buffer {
        let part = read(fd, buffer + done, Int(count) - done)
        if part < 0 && errno == EINTR { continue }
        if part < 0 { return -1 }
        if part == 0 { break }
        done += part
    }
    return Int32(done)
}

@_cdecl("pam_modutil_write")
public func c_modutil_write(_ fd: Int32, _ buffer: PAMCString?, _ count: Int32) -> Int32 {
    var done = 0
    while done < Int(count), let buffer {
        let part = write(fd, buffer + done, Int(count) - done)
        if part < 0 && errno == EINTR { continue }
        if part < 0 { return -1 }
        if part == 0 { break }
        done += part
    }
    return Int32(done)
}

/// Тази библиотека не пише в audit подсистемата на ядрото.
@_cdecl("pam_modutil_audit_write")
public func c_modutil_audit_write(_ handle: OpaquePointer?, _ type: Int32, _ message: PAMCString?, _ code: Int32) -> Int32 {
    PAMStatus.success.rawValue
}

/// Подготвя дескрипторите на помощна програма (в детето, преди exec).
/// Режим: 0 = не пипай, 1 = четене от празна тръба / запис в затворена, 2 = /dev/null.
@_cdecl("pam_modutil_sanitize_helper_fds")
public func c_modutil_sanitize_fds(_ handle: OpaquePointer?, _ input: Int32, _ output: Int32, _ error: Int32) -> Int32 {
    func redirect(_ fd: Int32, _ mode: Int32) -> Bool {
        switch mode {
        case 0: return true
        case 1:
            var ends: [Int32] = [-1, -1]
            guard pipe(&ends) == 0 else { return false }
            let kept = fd == 0 ? ends[0] : ends[1]
            let copied = kept == fd || dup2(kept, fd) == fd
            for end in ends where end != fd { close(end) }
            return copied
        default:
            let null = open("/dev/null", fd == 0 ? O_RDONLY : O_WRONLY)
            guard null >= 0 else { return false }
            let copied = null == fd || dup2(null, fd) == fd
            if null != fd { close(null) }
            return copied
        }
    }
    guard redirect(0, input), redirect(1, output), redirect(2, error) else { return -1 }
    var limit = rlimit()
    #if os(Linux)
    let got = getrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &limit) == 0
    #else
    let got = getrlimit(RLIMIT_NOFILE, &limit) == 0
    #endif
    let highest = got
        && limit.rlim_cur <= 65536 ? Int32(limit.rlim_cur) : 65536
    for fd in 3..<max(highest, 4) { close(fd) }
    return 0
}

// MARK: временно сваляне на правата

@_cdecl("pam_modutil_drop_priv")
public func c_modutil_drop_priv(_ handle: OpaquePointer?, _ saved: UnsafeMutablePointer<pam_modutil_privs>?,
                                _ user: UnsafePointer<passwd>?) -> Int32 {
    guard let saved, let user, saved.pointee.is_dropped == 0 else { return -1 }
    // Без root няма какво да се сваля: върши работа само за самия потребител.
    if geteuid() != 0 { return geteuid() == user.pointee.pw_uid ? 0 : -1 }

    let count = getgroups(0, nil)
    guard count >= 0 else { return -1 }
    if count > Int32(saved.pointee.number_of_groups) || saved.pointee.grplist == nil {
        guard let list = calloc(Int(max(count, 1)), MemoryLayout<gid_t>.stride) else { return -1 }
        saved.pointee.grplist = list.bindMemory(to: gid_t.self, capacity: Int(max(count, 1)))
        saved.pointee.allocated = 1
    }
    saved.pointee.number_of_groups = getgroups(count, saved.pointee.grplist)
    guard saved.pointee.number_of_groups >= 0 else { return -1 }
    saved.pointee.old_gid = getegid()
    saved.pointee.old_uid = geteuid()
    guard initgroups(user.pointee.pw_name, user.pointee.pw_gid) == 0, setegid(user.pointee.pw_gid) == 0,
          seteuid(user.pointee.pw_uid) == 0 else {
        _ = restore(saved)
        return -1
    }
    saved.pointee.is_dropped = 1
    return 0
}

private func restore(_ saved: UnsafeMutablePointer<pam_modutil_privs>) -> Bool {
    let done = seteuid(saved.pointee.old_uid) == 0 && setegid(saved.pointee.old_gid) == 0
        && setgroups(.init(saved.pointee.number_of_groups), saved.pointee.grplist) == 0
    if saved.pointee.allocated != 0 {
        free(saved.pointee.grplist)
        saved.pointee.grplist = nil
        saved.pointee.allocated = 0
        saved.pointee.number_of_groups = 0
    }
    return done
}

@_cdecl("pam_modutil_regain_priv")
public func c_modutil_regain_priv(_ handle: OpaquePointer?, _ saved: UnsafeMutablePointer<pam_modutil_privs>?) -> Int32 {
    guard let saved else { return -1 }
    guard saved.pointee.is_dropped != 0 else { return 0 }
    saved.pointee.is_dropped = 0
    return restore(saved) ? 0 : -1
}
