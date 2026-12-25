// Порт на dtlogin/auth.c, частта за авторизация на сървъра:
// ValidAuthorization, GenerateAuthorization, SetProtoDisplayAuthorization,
// CleanUpFileName, MakeServerAuthFile, SaveServerAuthorizations,
// SetLocalAuthorization, SetAuthorization
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// НЕ Е ПОРТНАТ: XDM-AUTHORIZATION-1 (xdmauth.c). Той разчита на DES с 56-битов
// ключ през XdmcpWrap, който е счупен отдавна и не е нужен: MIT-MAGIC-COOKIE-1
// покрива локалните дисплеи, а за мрежа е по-добре SSH тунел. Затова
// `XdmcpPolicy(supportsXdmAuth: false)`. Ако някога се наложи, добавя се като
// още един AuthProtocolEntry (getXdmcpAuth е предвидено).
// Също махнати: SUN-DES-1 (Secure RPC) и MIT-KERBEROS-5 (не са включени в сборката).
//
// ПОПРАВКИ ПО СИГУРНОСТТА:
//  - mktemp() (състезание за името) -> mkstemp()
//  - файлът за сървъра се създава с O_EXCL|O_NOFOLLOW и режим 0600
//  - липсващ authDir вече е грешка, а не разгръщане на NULL

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct AuthProtocolEntry {
    public var name: [UInt8]
    public var getAuth: () throws -> XAuth
    /// Само за протоколи, които имат отделен XDMCP вариант (XDM-AUTHORIZATION-1).
    public var getXdmcpAuth: ((ProtoDisplay) -> Void)?

    public init(name: [UInt8], getAuth: @escaping () throws -> XAuth,
                getXdmcpAuth: ((ProtoDisplay) -> Void)? = nil) {
        self.name = name
        self.getAuth = getAuth
        self.getXdmcpAuth = getXdmcpAuth
    }

    public static let mitMagicCookieName = Array("MIT-MAGIC-COOKIE-1".utf8)

    public static var mitMagicCookie: AuthProtocolEntry {
        AuthProtocolEntry(name: mitMagicCookieName) { try MitAuth.makeAuth(name: mitMagicCookieName) }
    }
}

public final class Authorization {
    public var protocols: [AuthProtocolEntry]
    /// authDir от ресурсите (подразбиране /var/dt)
    public var authDir: String?
    /// Кой трябва да притежава authdir (0 = root). Подменя се само в тестове.
    public var requiredOwnerUID: uid_t = 0
    private let logger: Logger

    public init(protocols: [AuthProtocolEntry] = [.mitMagicCookie], authDir: String?,
                logger: Logger = .shared) {
        self.protocols = protocols
        self.authDir = authDir
        self.logger = logger
    }

    private func find(_ name: [UInt8]) -> AuthProtocolEntry? {
        protocols.first { $0.name == name }
    }

    /// ValidAuthorization
    public func isValid(_ name: [UInt8]) -> Bool { find(name) != nil }

    /// GenerateAuthorization
    public func generate(name: [UInt8]) -> XAuth? {
        let text = String(decoding: name, as: UTF8.self)
        logger.debug("GenerateAuthorization \(text)\n")
        guard let p = find(name) else {
            logger.debug("Unknown authorization \(text)\n")
            return nil
        }
        guard let auth = try? p.getAuth() else {
            logger.debug("Got (null)\n")
            return nil
        }
        logger.debug("Got (\(auth.name.count) \(String(decoding: auth.name, as: UTF8.self))) "
            + auth.data.map { String($0, radix: 16) }.joined(separator: " ") + "\n")
        return auth
    }

    /// SetProtoDisplayAuthorization
    public func setProtoDisplayAuthorization(_ pdpy: ProtoDisplay, authorizationName name: [UInt8]) {
        pdpy.fileAuthorization = nil
        pdpy.xdmcpAuthorization = nil
        guard let p = find(name) else { return }

        let auth: XAuth?
        if let xdmcp = p.getXdmcpAuth {
            xdmcp(pdpy)
            auth = pdpy.xdmcpAuthorization
        } else {
            auth = try? p.getAuth()
            pdpy.fileAuthorization = auth
            pdpy.xdmcpAuthorization = nil
        }
        logger.debug(auth == nil ? "Got (null)\n"
                                 : "Got (\(auth!.name.count) \(String(decoding: auth!.name, as: UTF8.self)))\n")
    }

    /// CleanUpFileName: '/' -> '_', '-' -> '.', без най-горния бит; най-много len-1 знака.
    public static func cleanUpFileName(_ src: String, maxLength len: Int) -> String {
        var remaining = len
        var out: [UInt8] = []
        for byte in src.utf8 {
            remaining -= 1
            if remaining <= 0 { break }
            switch byte & 0x7F {
            case UInt8(ascii: "/"): out.append(UInt8(ascii: "_"))
            case UInt8(ascii: "-"): out.append(UInt8(ascii: "."))
            case let c: out.append(c)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private func setAuthFile(_ d: ManagedDisplay, _ path: String?) {
        var r = d.resources
        r.authFile = path
        d.resources = r
    }

    /// MakeServerAuthFile: <authDir>/authdir/authfiles/A<име>-XXXXXX (0700 директории).
    func makeServerAuthFile(_ d: ManagedDisplay) -> Bool {
        if let client = d.clientAuthFile, !client.isEmpty {
            setAuthFile(d, client)
            return true
        }
        guard let base = authDir, !base.isEmpty else {
            logger.error("authDir is not set\n")
            return false
        }

        let dir1 = base + "/authdir"
        var st = stat()
        if stat(dir1, &st) == 0 {
            if st.st_uid != requiredOwnerUID, chown(dir1, requiredOwnerUID, st.st_gid) == -1 {
                logger.error("\(String(cString: strerror(errno)))\n")
                return false
            }
            if st.st_mode & 0o077 != 0, chmod(dir1, st.st_mode & 0o700) == -1 {
                logger.error("\(String(cString: strerror(errno)))\n")
                return false
            }
        } else if errno != ENOENT || mkdir(dir1, 0o700) < 0 {
            setAuthFile(d, nil)
            return false
        }

        let dir2 = dir1 + "/authfiles"
        if mkdir(dir2, 0o700) < 0 && errno != EEXIST {
            setAuthFile(d, nil)
            return false
        }

        let clean = Authorization.cleanUpFileName(d.name, maxLength: 255 - 8)
        guard let path = makeTemporaryFile(template: "\(dir2)/A\(clean)-XXXXXX") else {
            setAuthFile(d, nil)
            return false
        }
        setAuthFile(d, path)
        return true
    }

    /// SaveServerAuthorizations: записва записите в Xauthority файл за сървъра.
    public func saveServerAuthorizations(_ d: ManagedDisplay, auths: [XAuth]) -> Bool {
        let oldMask = umask(0o077)
        defer { umask(oldMask) }

        if d.resources.authFile == nil && !makeServerAuthFile(d) { return false }
        guard let path = d.resources.authFile else { return false }

        _ = unlink(path)
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            logger.debug("Can't creat auth file \(path)\n")
            logger.error(MessageFormat.format(
                logger.messages.message(set: 4, number: 6,
                    default: "Can not open server authorization file %1$s\n"), [path]))
            setAuthFile(d, nil)
            return false
        }
        defer { close(fd) }

        logger.debug("File: \(path) auths: \(auths.count)\n")
        var ok = true
        for a in auths where !a.data.isEmpty {
            if !writeBytes(fd: fd, XauthFile.encode(a)) {
                logger.error(MessageFormat.format(
                    logger.messages.message(set: 4, number: 7,
                        default: "Cannot write server authorization file %1$s\n"), [path]))
                ok = false
                setAuthFile(d, nil)
                break
            }
        }
        return ok
    }

    /// SetLocalAuthorization: нови авторизации за дисплея и запис във файл.
    public func setLocalAuthorization(_ d: ManagedDisplay) {
        d.authorizations = []

        let auths = d.resources.authNames.compactMap { generate(name: Array($0.utf8)) }
        if saveServerAuthorizations(d, auths: auths) {
            d.authorizations = auths
        }
    }

    /// SetAuthorization: подава ключовете на Xlib (XSetAuthorization) в процеса.
    public func setAuthorization(_ d: ManagedDisplay,
                                 xSetAuthorization: (_ name: [UInt8], _ data: [UInt8]) -> Void) {
        let skipped = [Array("SUN-DES-1".utf8), Array("MIT-KERBEROS-5".utf8)]
        for a in d.authorizations where !skipped.contains(a.name) {
            xSetAuthorization(a.name, a.data)
        }
    }
}
