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
