import CLogin
import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Откъде се четат акаунтите; пътищата се подменят в тестовете.
struct UnixAccounts {
    var passwdFile: String?
    var shadowFile = "/etc/shadow"

    static let system = UnixAccounts()

    /// BSD: хешът и сроковете са в master.passwd, който getpwnam() чете за root.
    #if os(Linux)
    private static let usesMasterPasswd = false
    #else
    private static let usesMasterPasswd = true
    #endif

    func find(_ name: String) -> UnixAccount? {
        var account: UnixAccount
        if let passwdFile {
            guard let fields = Self.fields(of: name, in: passwdFile), fields.count >= 4, let uid = uid_t(fields[2]) else {
                return nil
            }
            account = UnixAccount(name: name, uid: uid, hash: fields[1])
        } else {
            guard let entry = getpwnam(name)?.pointee else { return nil }
            account = UnixAccount(name: name, uid: entry.pw_uid, hash: entry.pw_passwd.map { String(cString: $0) })
        }
        guard account.hash == "x" || account.hash?.hasPrefix("##") == true || account.hash == "*"
                || (Self.usesMasterPasswd && passwdFile == nil) else { return account }

        if passwdFile != nil {
            guard let fields = Self.fields(of: name, in: shadowFile), fields.count >= 8 else { return account }
            func number(_ index: Int) -> Int { Int(fields[index]) ?? -1 }
            account.hash = fields[1]
            account.aging = .init(lastChange: number(2), minimum: number(3), maximum: number(4),
                                  warning: number(5), inactive: number(6), expires: number(7))
        } else if let entry = getspnam(name)?.pointee {
            account.hash = entry.sp_pwdp.map { String(cString: $0) }
            account.aging = .init(lastChange: entry.sp_lstchg, minimum: entry.sp_min, maximum: entry.sp_max,
                                  warning: entry.sp_warn, inactive: entry.sp_inact, expires: entry.sp_expire)
            // Без root на мястото на хеша стои "*".
            if Self.usesMasterPasswd && geteuid() != 0 { account.hash = nil }
        } else if geteuid() != 0 {
            account.hash = nil
        }
        return account
    }

    static func fields(of name: String, in file: String) -> [String]? {
        readText(file)?.split(separator: "\n").first { $0.hasPrefix(name + ":") }?
            .split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    }

    /// Записва нов хеш и днешна дата в shadow файла, с нов файл и rename.
    func store(hash: String, for name: String, today: Int) -> PAMStatus {
        let isSystem = passwdFile == nil
        if isSystem && Self.usesMasterPasswd {
            return storeWithPW(hash: hash, for: name, mustChangeAt: Int(cde_next_password_change(name)))
        }
        if isSystem {
            guard lckpwdf() == 0 else { return .authTokenLockBusy }
        }
        defer { if isSystem { ulckpwdf() } }

        var info = stat()
        guard stat(shadowFile, &info) == 0, let text = readText(shadowFile) else { return .authTokenError }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let index = lines.firstIndex(where: { $0.hasPrefix(name + ":") }) else { return .userUnknown }
        var fields = lines[index].split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 3 else { return .authTokenError }
        fields[1] = hash
        fields[2] = String(today)
        lines[index] = fields.joined(separator: ":")

        let temporary = shadowFile + ".cde-new"
        unlink(temporary)
        let fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return .authTokenError }
        let bytes = Array(lines.joined(separator: "\n").utf8)
        let written = bytes.withUnsafeBytes { buffer in
            c_modutil_write(fd, buffer.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(buffer.count))
        }
        let complete = Int(written) == bytes.count && fchown(fd, info.st_uid, info.st_gid) == 0
            && fchmod(fd, info.st_mode & 0o7777) == 0 && fsync(fd) == 0
        guard close(fd) == 0, complete, rename(temporary, shadowFile) == 0 else {
            unlink(temporary)
            return .authTokenError
        }
        return .success
    }
}

extension UnixAccounts {
    /// pw(8) на FreeBSD заключва и обновява master.passwd и базите му. Хешът
    /// минава през тръба, за да не се вижда в списъка с процеси.
    func storeWithPW(hash: String, for name: String, mustChangeAt date: Int, program: String = "/usr/sbin/pw") -> PAMStatus {
        guard access(program, X_OK) == 0 else { return .authTokenError }
        // Процесът може да чака децата си сам; тук изходният код е нужен.
        let previous = signal(SIGCHLD, SIG_DFL)
        let previousPipe = signal(SIGPIPE, SIG_IGN)
        defer { _ = signal(SIGCHLD, previous); _ = signal(SIGPIPE, previousPipe) }
        return cpam_store_with_pw(program, name, String(date), hash) == 0 ? .success : .authTokenError
    }
}
