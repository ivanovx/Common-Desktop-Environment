/// What the program that shows the saver tells it: DTSAVERINFO="<serial>
/// <count> <window> ...", windows in hexadecimal (DtSvc Saver.c).
public struct SaverInfo: Equatable, Sendable {
    public var serial: UInt16
    public var windows: [UInt]

    public init?(_ text: String) {
        let words = text.split(separator: " ")
        guard words.count >= 3, let serial = UInt16(words[0]), let count = Int(words[1]), count > 0 else { return nil }
        windows = words[2...].prefix(count).compactMap { UInt($0.hasPrefix("0x") ? $0.dropFirst(2) : $0, radix: 16) }
        guard windows.count == count else { return nil }
        self.serial = serial
    }
}
