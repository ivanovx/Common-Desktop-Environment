// Формат на XDMCP съобщенията (RFC "X Display Manager Control Protocol", версия 1).
// Замества XdmcpRead*/XdmcpWrite* от libXdmcp: чист Swift, без зависимост.
//
// Всички числа са big-endian.
//   ARRAY8        : CARD16 дължина, после байтове
//   ARRAY16       : CARD8 брой, после CARD16 стойности
//   ARRAYofARRAY8 : CARD8 брой, после ARRAY8
//   Заглавие      : CARD16 версия, CARD16 операция, CARD16 дължина на останалото

public let xdmProtocolVersion: UInt16 = 1
public let xdmUDPPort: UInt16 = 177
public let xdmMaxMessageLength = 8192

public enum XdmcpOpcode: UInt16 {
    case broadcastQuery = 1, query, indirectQuery, forwardQuery
    case willing, unwilling, request, accept, decline
    case manage, refuse, failed, keepAlive, alive
}

public struct XdmcpHeader: Equatable {
    public var version: UInt16
    public var opcode: UInt16
    public var length: UInt16
}

public struct XdmcpReader {
    private let bytes: [UInt8]
    public private(set) var position = 0

    public init(_ bytes: [UInt8]) { self.bytes = bytes }

    public var remaining: Int { bytes.count - position }

    public mutating func readCard8() -> UInt8? {
        guard remaining >= 1 else { return nil }
        defer { position += 1 }
        return bytes[position]
    }

    public mutating func readCard16() -> UInt16? {
        guard remaining >= 2 else { return nil }
        defer { position += 2 }
        return UInt16(bytes[position]) << 8 | UInt16(bytes[position + 1])
    }

    public mutating func readCard32() -> UInt32? {
        guard remaining >= 4 else { return nil }
        defer { position += 4 }
        return bytes[position..<position + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    public mutating func readHeader() -> XdmcpHeader? {
        guard let v = readCard16(), let o = readCard16(), let l = readCard16() else { return nil }
        return XdmcpHeader(version: v, opcode: o, length: l)
    }

    public mutating func readArray8() -> [UInt8]? {
        guard let n = readCard16(), remaining >= Int(n) else { return nil }
        defer { position += Int(n) }
        return Array(bytes[position..<position + Int(n)])
    }

    public mutating func readArray16() -> [UInt16]? {
        guard let n = readCard8() else { return nil }
        var out: [UInt16] = []
        for _ in 0..<Int(n) {
            guard let v = readCard16() else { return nil }
            out.append(v)
        }
        return out
    }

    public mutating func readArrayOfArray8() -> [[UInt8]]? {
        guard let n = readCard8() else { return nil }
        var out: [[UInt8]] = []
        for _ in 0..<Int(n) {
            guard let a = readArray8() else { return nil }
            out.append(a)
        }
        return out
    }
}

public struct XdmcpWriter {
    public private(set) var bytes: [UInt8] = []
    public init() {}

    public mutating func writeCard8(_ v: UInt8) { bytes.append(v) }

    public mutating func writeCard16(_ v: UInt16) {
        bytes.append(UInt8(v >> 8)); bytes.append(UInt8(v & 0xFF))
    }

    public mutating func writeCard32(_ v: UInt32) {
        for shift in stride(from: 24, through: 0, by: -8) { bytes.append(UInt8((v >> UInt32(shift)) & 0xFF)) }
    }

    public mutating func writeArray16(_ a: [UInt16]) {
        let n = min(a.count, Int(UInt8.max))
        writeCard8(UInt8(n))
        for v in a.prefix(n) { writeCard16(v) }
    }

    public mutating func writeArray8(_ a: [UInt8]) {
        let n = min(a.count, Int(UInt16.max))
        writeCard16(UInt16(n))
        bytes += a.prefix(n)
    }

    public mutating func writeArrayOfArray8(_ a: [[UInt8]]) {
        let n = min(a.count, Int(UInt8.max))
        writeCard8(UInt8(n))
        for item in a.prefix(n) { writeArray8(item) }
    }

    /// Готов пакет: заглавие (с изчислена дължина) + съдържание.
    public static func packet(_ opcode: XdmcpOpcode,
                              _ build: (inout XdmcpWriter) -> Void) -> [UInt8] {
        var payload = XdmcpWriter()
        build(&payload)
        var out = XdmcpWriter()
        out.writeCard16(xdmProtocolVersion)
        out.writeCard16(opcode.rawValue)
        out.writeCard16(UInt16(clamping: payload.bytes.count))
        return out.bytes + payload.bytes
    }
}
