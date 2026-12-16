// Порт на dtlogin/socket.c: CreateWellKnownSockets, DestroyWellKnownSockets,
// AnyWellKnownSockets, GetChooserAddr, UDP предаване.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Само IPv4, както в C (UDP порт requestPort, TCP сокет за chooser).
// Махнати: DNETCONN, STREAMSCONN (мъртви платформи).
// XdmcpFill/XdmcpFlush са UDPTransport.receive/send.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

#if canImport(Glibc)
let xdmSockDgram = Int32(SOCK_DGRAM.rawValue)
let xdmSockStream = Int32(SOCK_STREAM.rawValue)
#else
let xdmSockDgram = SOCK_DGRAM
let xdmSockStream = SOCK_STREAM
#endif

/// Датаграмен транспорт: истински UDP сокет или фалшив в тестовете.
public protocol DatagramTransport: AnyObject {
    func receive() -> (data: [UInt8], from: NetAddress)?
    @discardableResult func send(_ data: [UInt8], to: NetAddress) -> Bool
}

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

public final class XdmcpSockets {
    public private(set) var xdmcpFd: Int32 = -1
    public private(set) var chooserFd: Int32 = -1

    private let logger: Logger
    public var registerCloseOnFork: (Int32) -> Void = { _ in }

    public init(logger: Logger = .shared) { self.logger = logger }

    /// AnyWellKnownSockets
    public var anyWellKnownSockets: Bool { xdmcpFd != -1 || chooserFd != -1 }

    /// CreateWellKnownSockets: UDP на requestPort и слушащ TCP сокет за chooser.
    /// requestPort = 0 значи без XDMCP. `registerHostname` замества
    /// registerHostname() от xdmcp.c.
    public func createWellKnownSockets(requestPort: Int, localHostname: String,
                                       registerHostname: (String) -> Void) {
        guard requestPort != 0 else { return }

        logger.debug("creating socket \(requestPort)\n")
        xdmcpFd = socket(AF_INET, xdmSockDgram, 0)
        if xdmcpFd == -1 {
            logger.error(MessageFormat.format(
                logger.messages.message(set: 4, number: 55,
                    default: "Socket creation failed on port %1$d\n"),
                [String(requestPort)]))
            return
        }
        registerHostname(localHostname)
        registerCloseOnFork(xdmcpFd)

        var sin = sockaddr_in()
        #if os(FreeBSD) || os(OpenBSD) || os(NetBSD)
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = UInt16(truncatingIfNeeded: requestPort).bigEndian
        sin.sin_addr.s_addr = 0   // INADDR_ANY

        logger.debug("binding to port \(requestPort)\n")
        let rc = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(xdmcpFd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc == -1 {
            let err = errno
            logger.error(MessageFormat.format(
                logger.messages.message(set: 4, number: 56,
                    default: "error binding socket address %1$d, errno = %2$d\n"),
                [String(requestPort), String(err)]))
            close(xdmcpFd)
            xdmcpFd = -1
            return
        }

        // Неvързан TCP сокет: listen() го вързва към свободен порт; GetChooserAddr го чете.
        chooserFd = socket(AF_INET, xdmSockStream, 0)
        logger.debug("Created chooser socket \(chooserFd)\n")
        if chooserFd == -1 {
            logger.error("Chooser socket creation failed, errno = \(errno)\n")
            return
        }
        listen(chooserFd, 5)
    }

    /// DestroyWellKnownSockets
    public func destroyWellKnownSockets() {
        if xdmcpFd != -1 { close(xdmcpFd); xdmcpFd = -1 }
        if chooserFd != -1 { close(chooserFd); chooserFd = -1 }
    }

    /// GetChooserAddr: адресът, на който слуша chooser сокетът.
    public func chooserAddress() -> NetAddress? {
        guard chooserFd != -1 else { return nil }
        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let rc = withUnsafeMutablePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(chooserFd, $0, &length)
            }
        }
        guard rc == 0 else { return nil }
        return withUnsafePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { NetAddress(sockaddr: $0) }
        }
    }

    /// Замества select() върху двата сокета във WaitForSomething (dm.c).
    /// `timeout` в секунди; nil = безкрайно.
    public func pollReadable(timeout: Double?) -> (xdmcp: Bool, chooser: Bool) {
        var fds: [pollfd] = []
        var map: [(isXdmcp: Bool, index: Int)] = []
        if xdmcpFd != -1 { map.append((true, fds.count)); fds.append(pollfd(fd: xdmcpFd, events: Int16(POLLIN), revents: 0)) }
        if chooserFd != -1 { map.append((false, fds.count)); fds.append(pollfd(fd: chooserFd, events: Int16(POLLIN), revents: 0)) }
        guard !fds.isEmpty else { return (false, false) }

        let ms = timeout.map { Int32(max(0, $0 * 1000)) } ?? -1
        let n = poll(&fds, nfds_t(fds.count), ms)
        guard n > 0 else { return (false, false) }

        var result = (xdmcp: false, chooser: false)
        for entry in map where fds[entry.index].revents & Int16(POLLIN) != 0 {
            if entry.isXdmcp { result.xdmcp = true } else { result.chooser = true }
        }
        return result
    }
}
