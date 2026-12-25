// Порт на dtlogin/netaddr.c
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).
//
// Махнати: STREAMSCONN, DECnet, Chaos (мъртви платформи). Добавено: IPv6.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Стойностите на Family* от X11/X.h и Xauth.
public enum XFamily {
    public static let internet = 0
    public static let internet6 = 6
    public static let local = 256
    public static let wild = 65535
}

/// Адрес на мрежов клиент, разложен на семейство, порт и адрес (в мрежов ред).
public struct NetAddress: Equatable {
    public let family: Int32
    public let port: [UInt8]
    public let address: [UInt8]

    public init(family: Int32, port: [UInt8], address: [UInt8]) {
        self.family = family
        self.port = port
        self.address = address
    }

    /// `sa` трябва да сочи към пълна структура (напр. sockaddr_storage),
    /// не само към 16-байтов sockaddr: за AF_UNIX и AF_INET6 четем по-далеч.
    public init(sockaddr sa: UnsafePointer<sockaddr>) {
        let fam = Int32(sa.pointee.sa_family)
        var port: [UInt8] = []
        var addr: [UInt8] = []
        switch fam {
        case AF_INET:
            sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { p in
                port = withUnsafeBytes(of: p.pointee.sin_port) { Array($0) }
                addr = withUnsafeBytes(of: p.pointee.sin_addr) { Array($0) }
            }
        case AF_INET6:
            sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { p in
                port = withUnsafeBytes(of: p.pointee.sin6_port) { Array($0) }
                addr = withUnsafeBytes(of: p.pointee.sin6_addr) { Array($0) }
            }
        case AF_UNIX:
            sa.withMemoryRebound(to: sockaddr_un.self, capacity: 1) { p in
                addr = withUnsafeBytes(of: p.pointee.sun_path) {
                    Array($0.prefix(while: { $0 != 0 }))
                }
            }
        default:
            break
        }
        self.family = fam
        self.port = port
        self.address = addr
    }

    /// ConvertAddr: X11 семейство или -1 за непознато.
    public var xFamily: Int {
        switch family {
        case AF_UNSPEC, AF_UNIX: return XFamily.local
        case AF_INET:            return XFamily.internet
        case AF_INET6:           return XFamily.internet6
        default:                 return -1
        }
    }

    // addressEqual() от C версията е просто == (семейство, порт и адрес).
    // Дължините len1/len2 вече са излишни: масивите носят дължината си.
}

// MARK: sockaddr за sendto()

extension NetAddress {
    /// Изгражда sockaddr за AF_INET/AF_INET6 (за sendto/bind). nil за другите семейства
    /// или при грешна дължина на порта/адреса.
    public func withSockaddr<R>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R? {
        switch family {
        case AF_INET:
            guard address.count == 4, port.count == 2 else { return nil }
            var sin = sockaddr_in()
            #if os(FreeBSD) || os(OpenBSD) || os(NetBSD)
            sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            #endif
            sin.sin_family = sa_family_t(AF_INET)
            withUnsafeMutableBytes(of: &sin.sin_port) { $0.copyBytes(from: port) }
            withUnsafeMutableBytes(of: &sin.sin_addr) { $0.copyBytes(from: address) }
            return withUnsafePointer(to: &sin) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    body($0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        case AF_INET6:
            guard address.count == 16, port.count == 2 else { return nil }
            var sin6 = sockaddr_in6()
            #if os(FreeBSD) || os(OpenBSD) || os(NetBSD)
            sin6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            #endif
            sin6.sin6_family = sa_family_t(AF_INET6)
            withUnsafeMutableBytes(of: &sin6.sin6_port) { $0.copyBytes(from: port) }
            withUnsafeMutableBytes(of: &sin6.sin6_addr) { $0.copyBytes(from: address) }
            return withUnsafePointer(to: &sin6) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    body($0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
        default:
            return nil
        }
    }
}
