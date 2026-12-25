// XDR encoding and decoding with the ToolTalk-specific conventions of
// lib/util (tt_string.C, tt_new_ptr.C, tt_object_list.C).
//
// Every coder carries the ToolTalk XDR *version* (the `_Tt_xdr_version` that
// the C code keeps in a global). It selects the string encoding and a few
// version-dependent fields; on the wire it equals the RPC version of the call.

public struct XDRError: Error, CustomStringConvertible, Sendable {
    public let description: String
    public init(_ description: String) { self.description = description }
    static let truncated = XDRError("truncated XDR data")
}

public struct XDRWriter: Sendable {
    public private(set) var bytes: [UInt8] = []
    public var version: Int32

    public init(version: Int32 = TtProtocol.rpcVersion, capacity: Int = 256) {
        self.version = version
        bytes.reserveCapacity(capacity)
    }

    public mutating func uint(_ value: UInt32) {
        bytes.append(UInt8(truncatingIfNeeded: value >> 24))
        bytes.append(UInt8(truncatingIfNeeded: value >> 16))
        bytes.append(UInt8(truncatingIfNeeded: value >> 8))
        bytes.append(UInt8(truncatingIfNeeded: value))
    }

    public mutating func int(_ value: Int32) { uint(UInt32(bitPattern: value)) }
    public mutating func bool(_ value: Bool) { uint(value ? 1 : 0) }
    public mutating func `enum`<E: TtEnumeration>(_ value: E) { int(value.rawValue) }

    /// Fixed-length opaque data padded to a four byte boundary.
    public mutating func fixedOpaque<C: Collection>(_ value: C) where C.Element == UInt8 {
        bytes.append(contentsOf: value)
        let pad = (4 - value.count % 4) % 4
        if pad > 0 { bytes.append(contentsOf: repeatElement(0, count: pad)) }
    }

    /// Variable length opaque (`xdr_bytes`, `xdr_string`).
    public mutating func opaque<C: Collection>(_ value: C) where C.Element == UInt8 {
        uint(UInt32(value.count))
        fixedOpaque(value)
    }

    public mutating func raw(_ value: [UInt8]) { bytes.append(contentsOf: value) }

    /// `_Tt_string::xdr`: version 1 is `int len` + `xdr_bytes`, later versions
    /// use `-1` for a null string and plain padded bytes otherwise.
    public mutating func ttString(_ value: String?) {
        ttBytes(value.map { Array($0.utf8) })
    }

    public mutating func ttBytes(_ value: [UInt8]?) {
        if version == 1 {
            let data = value ?? []
            int(Int32(data.count))
            if !data.isEmpty { opaque(data) }
            return
        }
        guard let data = value else { int(-1); return }
        int(Int32(data.count))
        if !data.isEmpty { fixedOpaque(data) }
    }

    /// `_Tt_object_ptr::xdr` null flag.
    public mutating func pointer<T>(_ value: T?, _ body: (inout XDRWriter, T) -> Void) {
        guard let value else { int(1); return }
        int(0)
        body(&self, value)
    }

    /// `_Tt_object_list::xdr`: count followed by every element.
    public mutating func list<T>(_ values: [T], _ body: (inout XDRWriter, T) -> Void) {
        int(Int32(values.count))
        for value in values { body(&self, value) }
    }

    public mutating func stringList(_ values: [String?]) {
        list(values) { $0.ttString($1) }
    }
}

public struct XDRReader: Sendable {
    public let bytes: [UInt8]
    public private(set) var offset: Int
    public var version: Int32
    /// Sanity bound for counts so a hostile peer cannot make us allocate.
    public var maximumCount = 1 << 20

    public init(_ bytes: [UInt8], offset: Int = 0, version: Int32 = TtProtocol.rpcVersion) {
        self.bytes = bytes
        self.offset = offset
        self.version = version
    }

    public var remaining: Int { bytes.count - offset }
    public var isAtEnd: Bool { offset >= bytes.count }

    public mutating func uint() throws -> UInt32 {
        guard offset + 4 <= bytes.count else { throw XDRError.truncated }
        let value = UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
        offset += 4
        return value
    }

    public mutating func int() throws -> Int32 { Int32(bitPattern: try uint()) }
    public mutating func bool() throws -> Bool { try uint() != 0 }
    public mutating func `enum`<E: TtEnumeration>(_ type: E.Type = E.self) throws -> E {
        E(rawValue: try int())!
    }

    public mutating func fixedOpaque(count: Int) throws -> ArraySlice<UInt8> {
        let padded = count + (4 - count % 4) % 4
        guard count >= 0, padded <= remaining else { throw XDRError.truncated }
        let slice = bytes[offset..<(offset + count)]
        offset += padded
        return slice
    }

    public mutating func opaque() throws -> [UInt8] {
        let count = try uint()
        guard count <= UInt32(remaining) else { throw XDRError("opaque length \(count) exceeds data") }
        return Array(try fixedOpaque(count: Int(count)))
    }

    public mutating func count() throws -> Int {
        let value = try int()
        guard value >= 0, Int(value) <= maximumCount, Int(value) <= remaining else {
            throw XDRError("invalid XDR element count \(value)")
        }
        return Int(value)
    }

    public mutating func ttBytes() throws -> [UInt8]? {
        let length = try int()
        if version == 1 {
            guard length > 0 else { return nil }
            let inner = try uint()
            guard inner <= UInt32(length), inner <= UInt32(remaining) else {
                throw XDRError("invalid version 1 string length")
            }
            return Array(try fixedOpaque(count: Int(inner)))
        }
        if length == -1 { return nil }
        if length == 0 { return [] }
        guard length > 0 else { throw XDRError("invalid string length \(length)") }
        return Array(try fixedOpaque(count: Int(length)))
    }

    public mutating func ttString() throws -> String? {
        guard let data = try ttBytes() else { return nil }
        // C strings end at the first NUL; keep that behaviour.
        let end = data.firstIndex(of: 0) ?? data.endIndex
        return String(decoding: data[..<end], as: UTF8.self)
    }

    public mutating func pointer<T>(_ body: (inout XDRReader) throws -> T) throws -> T? {
        let isNull = try int()
        return isNull != 0 ? nil : try body(&self)
    }

    public mutating func list<T>(_ body: (inout XDRReader) throws -> T) throws -> [T] {
        let n = try count()
        var values: [T] = []
        values.reserveCapacity(n)
        for _ in 0..<n { values.append(try body(&self)) }
        return values
    }

    public mutating func stringList() throws -> [String?] {
        try list { try $0.ttString() }
    }
}

public extension Optional where Wrapped == String {
    /// `_Tt_string::len()` treats a null string like an empty one.
    var isEmptyTt: Bool { self?.isEmpty ?? true }
    var orEmpty: String { self ?? "" }
}
