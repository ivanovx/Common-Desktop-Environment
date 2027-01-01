// Порт на dtlogin/xdmcp.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct SystemHostResolver: HostResolver {
    public init() {}
    public func hostName(forIPv4 address: [UInt8]) -> String? {
        guard address.count == 4 else { return nil }
        var sin = sockaddr_in()
        #if os(FreeBSD) || os(OpenBSD) || os(NetBSD)
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        sin.sin_family = sa_family_t(AF_INET)
        withUnsafeMutableBytes(of: &sin.sin_addr) { $0.copyBytes(from: address) }

        var host = [CChar](repeating: 0, count: 1025)
        let hostLength = host.count  // socklen_t on Linux, size_t on FreeBSD
        let rc = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in>.size),
                            &host, .init(hostLength), nil, 0, NI_NAMEREQD)
            }
        }
        guard rc == 0 else { return nil }
        return String(cString: host)
    }
}
