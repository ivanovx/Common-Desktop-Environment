// Порт на dtlogin/auth.c, частта за потребителя:
// SetUserAuthorization, RemoveUserAuthorization и помощните им
// (openFiles, DefineSelf, DefineLocal, writeLocalAuth, writeRemoteAuth, setAuthNumber)
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Работи върху ~/.Xauthority на потребителя (в C се вика след setuid()).
//
// РАЗЛИКИ ОТ C:
//  - списъкът с мрежови адреси е getifaddrs() вместо ioctl(SIOCGIFCONF)
//    (само IPv4, без 127.0.0.1, както в C); без WINTCP/STREAMS/DECnet
//  - mktemp() за резервния файл -> mkstemp()
//  - в C при резервния файл се правеше XauUnlockAuth(home) дори когато
//    заключването на home не е наше (трие чуждо заключване). Тук не.
//  - openFiles пише 4 нулеви байта само за проверка за място; в C те
//    оставаха в края на кратък файл. Тук файлът се реже до истинския размер.
//  - непознат тип на отдалечения адрес вече се пропуска (в C се записваше
//    запис с family -1 и боклук като адрес)
//  - нови файлове се създават с O_EXCL|O_NOFOLLOW и режим 0600

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public protocol NetworkInterfaces {
    func ipv4Addresses() -> [[UInt8]]
}

public struct SystemNetworkInterfaces: NetworkInterfaces {
    public init() {}
    public func ipv4Addresses() -> [[UInt8]] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var out: [[UInt8]] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            if let sa = entry.pointee.ifa_addr, Int32(sa.pointee.sa_family) == AF_INET {
                let sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                let bytes = withUnsafeBytes(of: sin.sin_addr) { Array($0) }
                if !out.contains(bytes) { out.append(bytes) }
            }
            cursor = entry.pointee.ifa_next
        }
        return out
    }
}

public struct UserAuthContext {
    public var home: String?            // HOME от userEnviron
    public var userAuthDir: String?     // userAuthDir на дисплея (за резервния файл)
    public var uid: uid_t
    public var gid: gid_t               // groups[0]
    public init(home: String?, userAuthDir: String?, uid: uid_t, gid: gid_t) {
        self.home = home
        self.userAuthDir = userAuthDir
        self.uid = uid
        self.gid = gid
    }
}

private struct EntrySink {
    var fd: Int32?
    var saved: [XAuth] = []
    var written = 0

    mutating func write(_ a: XAuth) {
        if let fd = fd {
            let bytes = XauthFile.encode(a)
            if writeBytes(fd: fd, bytes) { written += bytes.count }
        }
        saved.append(a)
    }

    /// checkEntry: съвпадение по family, address, number и name (не и data)
    func contains(_ a: XAuth) -> Bool {
        saved.contains {
            $0.family == a.family && $0.address == a.address
                && $0.number == a.number && $0.name == a.name
        }
    }
}

private struct OpenedFiles {
    var oldBytes: [UInt8]?
    var newFd: Int32
    var newName: String
}

public final class UserAuthorization {
    public var interfaces: NetworkInterfaces
    public var hostname: () -> String
    public var sleeper: (Int) -> Void = { s in if s > 0 { _ = sleep(UInt32(s)) } }
    private let logger: Logger

    public init(interfaces: NetworkInterfaces = SystemNetworkInterfaces(),
                hostname: @escaping () -> String = { LocalHost.name },
                logger: Logger = .shared) {
        self.interfaces = interfaces
        self.hostname = hostname
        self.logger = logger
    }

    // MARK: помощни

    /// setAuthNumber: номерът на дисплея от "хост:N.екран"; без ':' остава непроменен.
    static func authNumber(for name: String, current: [UInt8]) -> [UInt8] {
        guard let colon = name.lastIndex(of: ":") else { return current }
        let after = name[name.index(after: colon)...]
        let number = after.prefix(while: { $0 != "." })
        return Array(number.utf8)
    }

    private func writeLocalAuth(_ sink: inout EntrySink, _ auth: XAuth, displayName: String) {
        logger.debug("writeLocalAuth: \(displayName)\n")
        var a = auth
        a.number = Self.authNumber(for: displayName, current: a.number)

        for addr in interfaces.ipv4Addresses() where !addr.isEmpty && addr != [127, 0, 0, 1] {
            a.family = UInt16(XFamily.internet)
            a.address = addr
            sink.write(a)
        }
        a.family = UInt16(XFamily.local)
        a.address = Array(hostname().utf8.prefix(99))
        sink.write(a)
    }

    private func writeRemoteAuth(_ sink: inout EntrySink, _ auth: XAuth, peer: NetAddress?,
                                 displayName: String) {
        logger.debug("writeRemoteAuth: \(displayName)\n")
        guard let peer = peer else { return }
        var a = auth
        a.number = Self.authNumber(for: displayName, current: a.number)

        switch peer.xFamily {
        case XFamily.internet, XFamily.internet6:
            a.family = UInt16(peer.xFamily)
            a.address = peer.address
            sink.write(a)
        case XFamily.local:
            writeLocalAuth(&sink, auth, displayName: displayName)
        default:
            logger.debug("writeRemoteAuth: unsupported family\n")
        }
    }

    private func emit(_ sink: inout EntrySink, _ auth: XAuth, for d: ManagedDisplay) {
        if d.displayType.location == .local {
            writeLocalAuth(&sink, auth, displayName: d.name)
        } else {
            writeRemoteAuth(&sink, auth, peer: d.peer, displayName: d.name)
        }
    }

    /// openFiles: <име>-n за запис (с проба за място) и старото съдържание.
    private func openFiles(_ name: String) -> OpenedFiles? {
        let newName = name + "-n"
        let mask = umask(0o077)
        _ = unlink(newName)
        let fd = open(newName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        umask(mask)
        guard fd >= 0 else {
            logger.debug("can't open new file \(newName)\n")
            return nil
        }
        guard writeBytes(fd: fd, [0, 0, 0, 0]) else {
            logger.debug("can't write to new file \(newName)\n")
            close(fd)
            _ = unlink(newName)
            return nil
        }
        lseek(fd, 0, SEEK_SET)
        logger.debug("opens succeeded \(name) \(newName)\n")
        return OpenedFiles(oldBytes: readFileBytes(name), newFd: fd, newName: newName)
    }

    private func homeAuthorityPath(_ home: String) -> String {
        (home.hasSuffix("/") ? home : home + "/") + ".Xauthority"
    }

    /// Копира старите записи (без повторените), реже, затваря и подменя файла.
    /// true, ако новият файл е на мястото на стария.
    private func replace(name: String, opened o: OpenedFiles, sink: inout EntrySink) -> Bool {
        var st = stat()
        if o.oldBytes != nil, stat(name, &st) == 0 { _ = chmod(o.newName, st.st_mode & 0o777) }

        sink.fd = o.newFd
        for entry in XauthFile.decodeAll(o.oldBytes ?? []) where !sink.contains(entry) {
            logger.debug("Writing an entry\n")
            sink.write(entry)
        }
        _ = ftruncate(o.newFd, off_t(sink.written))
        close(o.newFd)

        if unlink(name) == -1 { logger.debug("unlink(\(name)) failed\n") }
        if link(o.newName, name) == -1 {
            logger.debug("link failed \(o.newName) \(name)\n")
            logger.error(logger.messages.message(set: 4, number: 12,
                default: "Can not move authorization into place\n"))
            return false
        }
        _ = unlink(o.newName)
        return true
    }

    // MARK: SetUserAuthorization

    /// Записва авторизациите на дисплея в ~/.Xauthority (или в резервен файл).
    /// Връща пътя за XAUTHORITY, ако не е стандартният ~/.Xauthority, иначе nil.
    @discardableResult
    public func set(display d: ManagedDisplay, context: UserAuthContext) -> String? {
        logger.debug("SetUserAuthorization\n")
        let auths = d.authorizations
        guard !auths.isEmpty else { return nil }

        var status = XauLockStatus.error
        var opened: OpenedFiles?
        var name = ""
        var useEnv = false
        var homeName = ""
        var backupName = ""

        if let home = context.home, !home.isEmpty {
            homeName = homeAuthorityPath(home)
            logger.debug("XauLockAuth \(homeName)\n")
            status = XauLock.lock(homeName, retries: 1, timeout: 2, dead: 10, sleeper: sleeper)
            if status == .success {
                if let o = openFiles(homeName) {
                    opened = o; name = homeName
                } else {
                    XauLock.unlock(homeName)
                    status = .error
                }
            }
        }

        if status != .success {
            if let dir = context.userAuthDir, !dir.isEmpty,
               let path = makeTemporaryFile(template: dir + "/.XauthXXXXXX") {
                backupName = path
                status = XauLock.lock(path, retries: 1, timeout: 2, dead: 10, sleeper: sleeper)
                if status == .success {
                    if let o = openFiles(path) {
                        opened = o; name = path; useEnv = true
                    } else {
                        XauLock.unlock(path)
                        status = .error
                    }
                }
            }
        }

        guard status == .success, let o = opened else {
            logger.debug("can't lock auth file \(homeName) or backup \(backupName)\n")
            logger.error(MessageFormat.format(
                logger.messages.message(set: 4, number: 11,
                    default: "Can not lock authorization file %1$s or backup %2$s\n"),
                [homeName, backupName]))
            return nil
        }

        var sink = EntrySink(fd: o.newFd)
        let cookie = AuthProtocolEntry.mitMagicCookieName
        let cookieIndex = auths.firstIndex { $0.name == cookie }
        logger.debug("\(auths.count) authorization protocols for \(d.name)\n")

        if let i = cookieIndex { emit(&sink, auths[i], for: d) }
        for (i, a) in auths.enumerated() where i != cookieIndex {
            var copy = a
            if copy.name == Array("MIT-KERBEROS-5".utf8) { copy.data = [] }
            emit(&sink, copy, for: d)
        }

        var envName: String? = name
        if !replace(name: name, opened: o, sink: &sink) {
            useEnv = true
            envName = o.newName
        }
        XauLock.unlock(name)

        if let path = envName {
            logger.debug("chown(\(path), \(context.uid), \(context.gid))\n")
            if chown(path, context.uid, context.gid) == -1 {
                logger.debug("chown failed: \(String(cString: strerror(errno)))\n")
            }
        }
        logger.debug("done SetUserAuthorization\n")
        return useEnv ? envName : nil
    }

    // MARK: RemoveUserAuthorization

    /// Маха записите на дисплея от ~/.Xauthority.
    public func remove(display d: ManagedDisplay, home: String?) {
        guard !d.authorizations.isEmpty, let home = home, !home.isEmpty else { return }
        logger.debug("RemoveUserAuthorization\n")

        let name = homeAuthorityPath(home)
        logger.debug("XauLockAuth \(name)\n")
        guard XauLock.lock(name, retries: 1, timeout: 2, dead: 10, sleeper: sleeper) == .success
        else { return }
        defer { XauLock.unlock(name) }

        guard let o = openFiles(name) else { return }

        var sink = EntrySink(fd: nil)                     // първо само събираме ключовете
        for a in d.authorizations { emit(&sink, a, for: d) }
        _ = replace(name: name, opened: o, sink: &sink)
    }
}
