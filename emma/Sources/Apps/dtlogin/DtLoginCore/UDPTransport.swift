// Порт на dtlogin/socket.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public final class UDPTransport: DatagramTransport {
    public let fd: Int32
    public init(fd: Int32) { self.fd = fd }

    /// XdmcpFill
    public func receive() -> (data: [UInt8], from: NetAddress)? {
        var buffer = [UInt8](repeating: 0, count: xdmMaxMessageLength)
        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)

        let n = buffer.withUnsafeMutableBytes { raw in
            withUnsafeMutablePointer(to: &storage) { sp in
                sp.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, raw.baseAddress, raw.count, 0, $0, &length)
                }
            }
        }
        guard n >= 0 else { return nil }

        let from = withUnsafePointer(to: &storage) { sp in
            sp.withMemoryRebound(to: sockaddr.self, capacity: 1) { NetAddress(sockaddr: $0) }
        }
        return (Array(buffer[0..<n]), from)
    }

    /// XdmcpFlush: true, ако е изпратен целият пакет.
    @discardableResult
    public func send(_ data: [UInt8], to: NetAddress) -> Bool {
        let sent = to.withSockaddr { sa, len in
            data.withUnsafeBytes { sendto(fd, $0.baseAddress, $0.count, 0, sa, len) }
        }
        return sent == data.count
    }
}
