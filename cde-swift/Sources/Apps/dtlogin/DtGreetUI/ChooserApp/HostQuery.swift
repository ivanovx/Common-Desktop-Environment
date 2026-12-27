import CDEText
import CCairo
import DtLoginCore
import DtPanelCore
import Foundation
import MotifGraphics
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Заявките по XDMCP, само IPv4.
final class HostQuery {
    let fd: Int32
    private let targets: [[UInt8]]

    init?(_ hosts: [String], interfaces: [[UInt8]] = SystemNetworkInterfaces().ipv4Addresses()) {
        #if os(Linux)
        fd = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #else
        fd = socket(AF_INET, SOCK_DGRAM, 0)
        #endif
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, 4)
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let resolver = SystemHostAddressResolver()
        targets = hosts.flatMap { host -> [[UInt8]] in
            if host == "BROADCAST" { return [[255, 255, 255, 255]] }
            if host.count == 8, let bytes = ChooserArguments.bytes(hex: host) { return [bytes] }
            return resolver.ipv4Address(ofHost: host).map { [$0] } ?? []
        }
    }

    deinit { close(fd) }

    private static func address(_ bytes: [UInt8], port: UInt16) -> sockaddr_in {
        var sin = sockaddr_in()
        #if os(FreeBSD) || os(OpenBSD) || os(NetBSD)
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = port.bigEndian
        withUnsafeMutableBytes(of: &sin.sin_addr) { $0.copyBytes(from: bytes.prefix(4)) }
        return sin
    }

    func send(port: UInt16 = 177) {
        for target in targets {
            let opcode: XdmcpOpcode = target == [255, 255, 255, 255] ? .broadcastQuery : .query
            let packet = XdmcpWriter.packet(opcode) { $0.writeArrayOfArray8([]) }
            var sin = Self.address(target, port: port)
            withUnsafePointer(to: &sin) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    _ = sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    static func decode(_ packet: [UInt8], from address: [UInt8]) -> FoundHost? {
        var reader = XdmcpReader(packet)
        guard let header = reader.readHeader(), header.opcode == XdmcpOpcode.willing.rawValue,
              reader.readArray8() != nil, let name = reader.readArray8(), let status = reader.readArray8() else { return nil }
        func text(_ bytes: [UInt8]) -> String {
            String(String(decoding: bytes, as: UTF8.self).unicodeScalars.filter { $0.value >= 32 }.map(Character.init))
        }
        return FoundHost(name: name.isEmpty ? address.map(String.init).joined(separator: ".") : text(name),
                         status: text(status), address: address)
    }

    /// Всички чакащи отговори.
    func receive() -> [FoundHost] {
        var found: [FoundHost] = []
        while true {
            var buffer = [UInt8](repeating: 0, count: 8192)
            var sin = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &sin) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
            }
            guard count >= 0 else { return found }
            let address = withUnsafeBytes(of: sin.sin_addr) { Array($0) }
            if let host = Self.decode(Array(buffer[0..<count]), from: address) { found.append(host) }
        }
    }

    /// Изборът към ProcessChooserSocket.
    static func reply(_ choice: [UInt8], _ arguments: ChooserArguments) -> Bool {
        guard let manager = arguments.manager else { return false }
        #if os(Linux)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var sin = address(manager.address, port: manager.port)
        let connected = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard connected == 0 else { return false }
        var writer = XdmcpWriter()
        writer.writeArray8(arguments.client)
        writer.writeCard16(arguments.connectionType)
        writer.writeArray8(choice)
        return write(fd, writer.bytes, writer.bytes.count) == writer.bytes.count
    }
}
