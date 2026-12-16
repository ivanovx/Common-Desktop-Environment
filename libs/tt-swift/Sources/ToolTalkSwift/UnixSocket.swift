import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

enum UnixSocket {
    static func setSendTimeout(_ fd: Int32, milliseconds: Int = 2000) {
        var timeout = timeval(tv_sec: milliseconds / 1000,
                              tv_usec: (milliseconds % 1000) * 1000)
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout,
                       socklen_t(MemoryLayout<timeval>.size))
    }

    static func makeListener(path: String, backlog: Int32 = 64) throws -> Int32 {
        guard path.utf8.count < 104 else { throw ToolTalkError.invalidSocketPath }
        if FileManager.default.fileExists(atPath: path) {
            throw ToolTalkError.connectionFailed("socket path already exists: \(path)")
        }
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        guard fd >= 0 else { throw ToolTalkError.connectionFailed(String(cString: strerror(errno))) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { bytes in
            bytes.initializeMemory(as: UInt8.self, repeating: 0)
            let destination = bytes.bindMemory(to: UInt8.self)
            for (index, byte) in pathBytes.enumerated() { destination[index] = byte }
        }
        let bound: Int32
        #if canImport(Glibc)
        bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Glibc.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #else
        bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #endif
        guard bound == 0 else {
            let message = String(cString: strerror(errno))
            _ = close(fd)
            throw ToolTalkError.connectionFailed("cannot bind \(path): \(message)")
        }
        guard listen(fd, backlog) == 0 else {
            let message = String(cString: strerror(errno))
            _ = close(fd)
            _ = unlink(path)
            throw ToolTalkError.connectionFailed("cannot listen on \(path): \(message)")
        }
        _ = chmod(path, mode_t(0o600))
        return fd
    }

    static func connect(path: String) throws -> Int32 {
        guard path.utf8.count < 104 else { throw ToolTalkError.invalidSocketPath }
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        guard fd >= 0 else { throw ToolTalkError.connectionFailed(String(cString: strerror(errno))) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { bytes in
            bytes.initializeMemory(as: UInt8.self, repeating: 0)
            let destination = bytes.bindMemory(to: UInt8.self)
            for (index, byte) in pathBytes.enumerated() { destination[index] = byte }
        }
        let result: Int32
        #if canImport(Glibc)
        result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Glibc.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #else
        result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #endif
        guard result == 0 else {
            let message = String(cString: strerror(errno))
            _ = close(fd)
            throw ToolTalkError.connectionFailed(message)
        }
        return fd
    }

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        #if os(Linux)
        let noSignalFlag = Int32(MSG_NOSIGNAL)
        #else
        let noSignalFlag: Int32 = 0
        #endif
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            while offset < rawBuffer.count {
                #if canImport(Glibc)
                let count = Glibc.send(fd, base.advanced(by: offset), rawBuffer.count - offset, noSignalFlag)
                #else
                let count = Darwin.send(fd, base.advanced(by: offset), rawBuffer.count - offset, noSignalFlag)
                #endif
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw ToolTalkError.connectionFailed(String(cString: strerror(errno))) }
                offset += count
            }
        }
    }

    static func readExactly(_ fd: Int32, count: Int) throws -> Data {
        var result = Data(count: count)
        try result.withUnsafeMutableBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            while offset < count {
                let received = recv(fd, base.advanced(by: offset), count - offset, 0)
                if received < 0 && errno == EINTR { continue }
                guard received > 0 else { throw ToolTalkError.connectionFailed("broker disconnected") }
                offset += received
            }
        }
        return result
    }

    static func readRPCRecord(_ fd: Int32, maximumSize: Int = 16 * 1024 * 1024) throws -> Data {
        var record = Data()
        while true {
            let markerData = try readExactly(fd, count: 4)
            let marker = markerData.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian }
            let isFinal = marker & 0x8000_0000 != 0
            let fragmentSize = Int(marker & 0x7fff_ffff)
            // RFC 5531 record markers can legally describe an empty fragment;
            // the next marker still advances the stream, and the total size
            // limit prevents an unbounded allocation.
            guard record.count <= maximumSize,
                  fragmentSize <= maximumSize - record.count else {
                throw ToolTalkXDRFailure.invalidRecord
            }
            record.append(try readExactly(fd, count: fragmentSize))
            if isFinal { return record }
        }
    }

    static func send(_ packet: ToolTalkPacket, on fd: Int32) throws {
        let payload = try JSONEncoder().encode(packet)
        guard payload.count <= 16 * 1024 * 1024 else { throw ToolTalkError.protocolError("packet exceeds 16 MiB") }
        var length = UInt32(payload.count).bigEndian
        let header = Data(bytes: &length, count: MemoryLayout<UInt32>.size)
        try writeAll(fd, header + payload)
    }

    static func receive(on fd: Int32) throws -> ToolTalkPacket {
        let header = try readExactly(fd, count: MemoryLayout<UInt32>.size)
        let length = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian }
        guard length > 0, length <= 16 * 1024 * 1024 else {
            throw ToolTalkError.protocolError("invalid frame size \(length)")
        }
        do { return try JSONDecoder().decode(ToolTalkPacket.self, from: readExactly(fd, count: Int(length))) }
        catch let error as ToolTalkError { throw error }
        catch { throw ToolTalkError.protocolError(error.localizedDescription) }
    }
}
