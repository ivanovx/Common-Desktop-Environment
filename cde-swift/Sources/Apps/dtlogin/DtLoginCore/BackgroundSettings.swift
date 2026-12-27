/// Първият ред на потока.
public struct BackgroundSettings: Equatable {
    public var mode: String
    /// 0xRRGGBB
    public var color: UInt32

    public init(mode: String, color: UInt32) { self.mode = mode; self.color = color }

    public init?(_ line: String) {
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\n" })
        guard parts.count == 2, parts[0].allSatisfy({ $0.isASCII && $0.isLetter }),
              parts[1].count == 7, parts[1].first == "#", let color = UInt32(parts[1].dropFirst(), radix: 16)
        else { return nil }
        self.init(mode: String(parts[0]), color: color)
    }

    public var line: String {
        let hex = String(color & 0xFFFFFF, radix: 16, uppercase: true)
        return "\(mode) #" + String(repeating: "0", count: 6 - hex.count) + hex + "\n"
    }
}
