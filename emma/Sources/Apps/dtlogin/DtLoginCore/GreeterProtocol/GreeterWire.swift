// Порт на dtlogin/vgproto.h.
// Оригинал: (c) 1987-1989 Hewlett-Packard, LGPL-2.0-or-later (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum GreeterWire {
    /// REQUEST_LIM_MAXLEN
    public static let maxLength = 512
    static let headerLength = 4

    // MARK: запис

    private static func append(_ value: UInt16, to bytes: inout [UInt8]) {
        withUnsafeBytes(of: value) { bytes += $0 }
    }

    /// Низ като в C: без NUL вътре и не по-дълъг от мястото в пакета.
    private static func cString(_ text: String, limit: Int) -> [UInt8] {
        var bytes = Array(text.utf8.prefix { $0 != 0 })
        if bytes.count > limit {
            bytes = Array(bytes.prefix(limit))
            // Не оставяй половин UTF-8 знак.
            while let last = bytes.last, last & 0xC0 == 0x80 { bytes.removeLast() }
            if let last = bytes.last, last >= 0xC0 { bytes.removeLast() }
        }
        return bytes + [0]
    }

    private static func packet(_ opcode: GreeterOpcode, _ body: [UInt8] = []) -> [UInt8] {
        var bytes: [UInt8] = [opcode.rawValue, 0]
        append(UInt16(headerLength + body.count), to: &bytes)
        return bytes + body
    }

    public static func encode(_ request: GreeterRequest) -> [UInt8] {
        switch request {
        case .exit: return packet(.exit)
        case .hostname: return packet(.hostname)
        case .expiredPassword: return packet(.expiredPassword)
        case .message(let id, let text):
            var body: [UInt8] = []
            append(id, to: &body)
            append(8, to: &body)
            return packet(.message, body + cString(text, limit: maxLength - 9))
        case .challenge(let echo, let id, let text, let userName):
            let prompt = cString(text, limit: 128)
            let name = userName.map { cString($0, limit: 256) }
            var body: [UInt8] = []
            withUnsafeBytes(of: Int32(echo ? 1 : 0)) { body += $0 }
            append(id, to: &body)
            append(16, to: &body)
            append(name == nil ? 0 : UInt16(16 + prompt.count), to: &body)
            append(0, to: &body)
            return packet(.challenge, body + prompt + (name ?? []))
        }
    }

    public static func encode(_ response: GreeterResponse) -> [UInt8] {
        func text(_ opcode: GreeterOpcode, _ value: String) -> [UInt8] {
            var body: [UInt8] = []
            append(6, to: &body)
            return packet(opcode, body + cString(value, limit: maxLength - 7))
        }
        switch response {
        case .exit: return packet(.exit)
        case .message: return packet(.message)
        case .hostname: return packet(.hostname)
        case .expiredPassword: return packet(.expiredPassword)
        case .clear: return packet(.clear)
        case .challenge(let value): return text(.challenge, value)
        case .language(let value): return text(.language, value)
        }
    }

    // MARK: четене

    private static func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16? {
        guard offset + 2 <= bytes.count else { return nil }
        return bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self) }
    }

    /// Текстът на отместването, записано в `field`.
    private static func string(_ bytes: [UInt8], field: Int) -> String? {
        guard let offset = u16(bytes, field), Int(offset) >= headerLength, Int(offset) < bytes.count,
              let end = bytes[Int(offset)...].firstIndex(of: 0) else { return nil }
        return String(decoding: bytes[Int(offset)..<end], as: UTF8.self)
    }

    public static func decodeRequest(_ bytes: [UInt8]) -> GreeterRequest? {
        guard let opcode = bytes.first.flatMap(GreeterOpcode.init(rawValue:)) else { return nil }
        switch opcode {
        case .exit: return .exit
        case .hostname: return .hostname
        case .expiredPassword: return .expiredPassword
        case .message:
            guard let id = u16(bytes, 4), let text = string(bytes, field: 6) else { return nil }
            return .message(id: id, text: text)
        case .challenge:
            guard bytes.count >= 14, let id = u16(bytes, 8), let text = string(bytes, field: 10) else { return nil }
            let echo = bytes[4..<8].contains { $0 != 0 }
            return .challenge(echo: echo, id: id, text: text, userName: string(bytes, field: 12))
        case .language, .clear: return nil
        }
    }

    public static func decodeResponse(_ bytes: [UInt8]) -> GreeterResponse? {
        guard let opcode = bytes.first.flatMap(GreeterOpcode.init(rawValue:)) else { return nil }
        switch opcode {
        case .exit: return .exit
        case .message: return .message
        case .hostname: return .hostname
        case .expiredPassword: return .expiredPassword
        case .clear: return .clear
        case .challenge: return string(bytes, field: 4).map { .challenge($0) }
        case .language: return string(bytes, field: 4).map { .language($0) }
        }
    }

    /// Един пакет от `fd`; nil при край, грешка или недопустима дължина.
    /// `wait` се вика преди всяко четене и може да хвърли (сигнал).
    public static func readPacket(fd: Int32, wait: () throws -> Void) rethrows -> [UInt8]? {
        var bytes: [UInt8] = []
        var wanted = headerLength
        while bytes.count < wanted {
            try wait()
            var chunk = [UInt8](repeating: 0, count: wanted - bytes.count)
            let count = read(fd, &chunk, chunk.count)
            if count < 0 && (errno == EINTR || errno == EAGAIN) { continue }
            guard count > 0 else { return nil }
            bytes += chunk[0..<count]
            if bytes.count == headerLength, wanted == headerLength {
                guard let length = u16(bytes, 2), (headerLength...maxLength).contains(Int(length)) else { return nil }
                wanted = Int(length)
            }
        }
        return bytes
    }

    public static func readPacket(fd: Int32) -> [UInt8]? { readPacket(fd: fd, wait: {}) }

    @discardableResult
    public static func write(_ bytes: [UInt8], to fd: Int32) -> Bool { writeBytes(fd: fd, bytes) }
}
