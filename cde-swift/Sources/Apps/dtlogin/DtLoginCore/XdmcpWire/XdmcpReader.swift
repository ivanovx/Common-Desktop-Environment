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
