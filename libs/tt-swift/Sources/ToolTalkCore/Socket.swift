// Thin, blocking BSD socket wrappers for the ToolTalk transports.

import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
import Darwin
#endif

public struct SocketError: Error, CustomStringConvertible, Sendable {
    public let description: String
    public init(_ operation: String, errno code: Int32 = errno) {
        description = "\(operation): \(String(cString: strerror(code)))"
    }
    public init(message: String) { description = message }
}

/// An owned stream socket file descriptor. Reads are expected from a single
/// thread at a time; writes are serialised internally so that several
/// threads can reply on the same connection.
public final class StreamSocket: @unchecked Sendable {
    public let fd: Int32
    private var closed = false
    private var writeLock = pthread_mutex_t()

    public init(fd: Int32) {
        self.fd = fd
        pthread_mutex_init(&writeLock, nil)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        #if os(Linux)
        // MSG_NOSIGNAL is used on send; nothing to do here.
        #else
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
    }

    deinit {
        close()
        pthread_mutex_destroy(&writeLock)
    }

    public func close() {
        pthread_mutex_lock(&writeLock)
        defer { pthread_mutex_unlock(&writeLock) }
        guard !closed else { return }
        closed = true
        _ = Glibc_close(fd)
    }

    /// Shuts the connection down so a blocked reader wakes up.
    public func shutdownBoth() { _ = shutdown(fd, Int32(SHUT_RDWR)) }

    public func setNoDelay() {
        var one: Int32 = 1
        _ = setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    public func setNonBlocking(_ on: Bool) {
        let flags = fcntl(fd, F_GETFL)
        _ = fcntl(fd, F_SETFL, on ? flags | O_NONBLOCK : flags & ~O_NONBLOCK)
    }

    /// Reads exactly `count` bytes; nil on orderly EOF before the first byte.
    public func read(exactly count: Int) throws -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: count)
        var got = 0
        while got < count {
            let n = buffer.withUnsafeMutableBytes { raw in
                recv(fd, raw.baseAddress! + got, count - got, 0)
            }
            if n > 0 { got += n; continue }
            if n == 0 {
                if got == 0 { return nil }
                throw SocketError(message: "connection closed")
            }
            if errno == EINTR { continue }
            throw SocketError("recv")
        }
        return buffer
    }

    /// Reads whatever is available (at most `maximum` bytes); nil on EOF.
    public func readSome(maximum: Int = 4096) throws -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: maximum)
        while true {
            let n = buffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress!, maximum, 0) }
            if n > 0 { return Array(buffer[0..<n]) }
            if n == 0 { return nil }
            if errno == EINTR { continue }
            if errno == EAGAIN || errno == EWOULDBLOCK { return [] }
            throw SocketError("recv")
        }
    }

    public func write(_ bytes: [UInt8]) throws {
        pthread_mutex_lock(&writeLock)
        defer { pthread_mutex_unlock(&writeLock) }
        guard !closed else { throw SocketError(message: "socket closed") }
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { raw -> Int in
                #if os(Linux)
                return send(fd, raw.baseAddress! + sent, bytes.count - sent, Int32(MSG_NOSIGNAL))
                #else
                return send(fd, raw.baseAddress! + sent, bytes.count - sent, 0)
                #endif
            }
            if n >= 0 { sent += n; continue }
            if errno == EINTR { continue }
            throw SocketError("send")
        }
    }

    /// One byte without blocking. A full buffer counts as sent: the reader
    /// has something to wake up for anyway.
    public func sendByte(_ byte: UInt8) -> Bool {
        var byte = byte
        #if os(Linux)
        let flags = Int32(MSG_NOSIGNAL) | Int32(MSG_DONTWAIT)
        #else
        let flags = Int32(MSG_DONTWAIT)
        #endif
        while true {
            if send(fd, &byte, 1, flags) == 1 { return true }
            if errno == EINTR { continue }
            return errno == EAGAIN || errno == EWOULDBLOCK
        }
    }

    public func writeRecord(_ payload: [UInt8]) throws { try write(RPCRecord.frame(payload)) }

    // MARK: construction

    public static func connectTCP(host: String, port: UInt16) throws -> StreamSocket {
        let fd = streamSocket(AF_INET)
        guard fd >= 0 else { throw SocketError("socket") }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else {
            _ = Glibc_close(fd)
            throw SocketError(message: "invalid IPv4 address \(host)")
        }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            _ = Glibc_close(fd)
            throw SocketError("connect \(host):\(port)", errno: code)
        }
        let s = StreamSocket(fd: fd)
        s.setNoDelay()
        return s
    }

    /// Connects to a Unix socket. `abstract` uses the Linux abstract namespace
    /// ("@path"), where X servers also listen: Xlib tries it first, and it is
    /// the only one left when /tmp/.X11-unix is read-only (WSLg).
    public static func connectUnix(path: String, abstract: Bool = false) throws -> StreamSocket {
        let fd = streamSocket(AF_UNIX)
        guard fd >= 0 else { throw SocketError("socket") }
        var address: sockaddr_un
        var length = socklen_t(MemoryLayout<sockaddr_un>.size)
        if abstract {
            address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let bytes = Array(path.utf8)
            let capacity = MemoryLayout.size(ofValue: address.sun_path)
            guard bytes.count + 1 <= capacity else {
                _ = Glibc_close(fd)
                throw SocketError(message: "socket path too long: \(path)")
            }
            withUnsafeMutableBytes(of: &address.sun_path) { raw in
                raw[0] = 0
                raw.baseAddress!.advanced(by: 1).copyMemory(from: bytes, byteCount: bytes.count)
            }
            length = socklen_t(MemoryLayout<sockaddr_un>.offset(of: \.sun_path)! + 1 + bytes.count)
        } else {
            do { address = try unixAddress(path) } catch { _ = Glibc_close(fd); throw error }
        }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, length)
            }
        }
        guard result == 0 else {
            let code = errno
            _ = Glibc_close(fd)
            throw SocketError("connect \(path)", errno: code)
        }
        return StreamSocket(fd: fd)
    }

    static func unixAddress(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { throw SocketError(message: "socket path too long: \(path)") }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return address
    }
}

/// A listening socket.
public final class ListeningSocket: @unchecked Sendable {
    public let fd: Int32
    public let port: UInt16
    public let path: String?

    private init(fd: Int32, port: UInt16, path: String?) {
        self.fd = fd
        self.port = port
        self.path = path
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    }

    deinit {
        _ = Glibc_close(fd)
        if let path { _ = unlink(path) }
    }

    /// A listening socket handed over by inetd or systemd, else nil.
    public static func adopt(fd: Int32) -> ListeningSocket? {
        var listening: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ACCEPTCONN, &listening, &size) == 0, listening != 0 else { return nil }
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        return ListeningSocket(fd: fd, port: named == 0 ? UInt16(bigEndian: address.sin_port) : 0, path: nil)
    }

    /// TCP on INADDR_ANY (or loopback only), port 0 = any free port.
    public static func tcp(port: UInt16 = 0, loopbackOnly: Bool = false, backlog: Int32 = 64) throws -> ListeningSocket {
        let fd = streamSocket(AF_INET)
        guard fd >= 0 else { throw SocketError("socket") }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = (loopbackOnly ? UInt32(0x7f00_0001) : UInt32(0)).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer -> Bool in
                bind(fd, pointer, length) == 0 && listen(fd, backlog) == 0
                    && getsockname(fd, pointer, &length) == 0
            }
        }
        guard bound else {
            let code = errno
            _ = Glibc_close(fd)
            throw SocketError("bind/listen", errno: code)
        }
        return ListeningSocket(fd: fd, port: UInt16(bigEndian: address.sin_port), path: nil)
    }

    public static func unix(path: String, backlog: Int32 = 64) throws -> ListeningSocket {
        let fd = streamSocket(AF_UNIX)
        guard fd >= 0 else { throw SocketError("socket") }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        _ = unlink(path)
        var address = try StreamSocket.unixAddress(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        guard bound, listen(fd, backlog) == 0 else {
            let code = errno
            _ = Glibc_close(fd)
            throw SocketError("bind \(path)", errno: code)
        }
        _ = chmod(path, 0o700)
        return ListeningSocket(fd: fd, port: 0, path: path)
    }

    /// Blocks for the next connection; nil once the listener is shut down.
    /// `timeout` in milliseconds, -1 for none.
    public func accept(timeout: Int32 = -1) -> StreamSocket? {
        while true {
            var entry = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&entry, 1, timeout) > 0 else {
                if errno == EINTR { continue }
                return nil
            }
            descriptorLock.lock()
            let client = Glibc_accept(fd, nil, nil)
            let code = errno
            let accepted = client >= 0 ? StreamSocket(fd: client) : nil
            descriptorLock.unlock()
            if let accepted {
                accepted.setNonBlocking(false)
                return accepted
            }
            switch code {
            case EINTR, ECONNABORTED, EAGAIN: continue
            case EMFILE, ENFILE: usleep(100_000) // until a client leaves
            default: return nil
            }
        }
    }

    public func shutdown() { _ = Glibc_shutdown(fd, Int32(SHUT_RDWR)) }
}

// Disambiguation helpers (methods named close/accept/shutdown shadow libc).
@inline(__always) func Glibc_close(_ fd: Int32) -> Int32 { close(fd) }
@inline(__always) func Glibc_accept(_ fd: Int32, _ a: UnsafeMutablePointer<sockaddr>?,
                                    _ l: UnsafeMutablePointer<socklen_t>?) -> Int32 { accept(fd, a, l) }

/// Held while an accepted descriptor is not marked close-on-exec yet, and
/// while a program is started, so that no child inherits a connection.
public let descriptorLock = NSLock()

/// Close-on-exec from birth, so a ptype launched by another thread never inherits it.
func streamSocket(_ family: Int32) -> Int32 {
    #if os(Linux)
    return socket(family, Int32(SOCK_STREAM.rawValue | SOCK_CLOEXEC.rawValue), 0)
    #else
    return socket(family, SOCK_STREAM, 0)
    #endif
}
@inline(__always) func Glibc_shutdown(_ fd: Int32, _ how: Int32) -> Int32 { shutdown(fd, how) }

#if os(Linux)
let SOCK_STREAM_VALUE = SOCK_STREAM.rawValue
#else
let SOCK_STREAM_VALUE = SOCK_STREAM
#endif

/// Local host identity as libtt computes it (`_Tt_global::get_local_host`):
/// the first IPv4 address of `gethostname()`.
public enum LocalHost {
    public static var name: String {
        var buffer = [CChar](repeating: 0, count: 256)
        guard gethostname(&buffer, buffer.count) == 0 else { return "localhost" }
        return String(cString: buffer)
    }

    public static var address: String { address(of: name) ?? "127.0.0.1" }

    public static func address(of host: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = Int32(SOCK_STREAM_VALUE)
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let info = result else { return nil }
        defer { freeaddrinfo(result) }
        guard let sa = info.pointee.ai_addr else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        return sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin -> String? in
            var addr = sin.pointee.sin_addr
            guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(buffer.count)) != nil else { return nil }
            return String(cString: buffer)
        }
    }
}
