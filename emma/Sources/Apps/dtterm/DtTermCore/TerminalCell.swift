/// One column of the screen: 16 bytes without references, so rows are copied,
/// compared and cleared as plain memory.
///
/// Colours: 0...15 the ANSI colours, 16...271 the 256-colour palette,
/// 0x1000000 | RGB a direct colour.
public struct TerminalCell: Equatable, Sendable {
    public struct Attributes: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let bold = Attributes(rawValue: 1)
        public static let faint = Attributes(rawValue: 2)
        public static let italic = Attributes(rawValue: 4)
        public static let inverse = Attributes(rawValue: 8)
        public static let strike = Attributes(rawValue: 16)
    }

    /// Set in `glyph` when the rest is an index in the ClusterTable.
    static let clusterFlag: UInt32 = 0x8000_0000

    /// A Unicode scalar, or a cluster of several (see ClusterTable).
    public internal(set) var glyph: UInt32 = 0x20
    public internal(set) var foreground: UInt32
    public internal(set) var background: UInt32
    public internal(set) var attributes: Attributes = []
    /// The number of lines under the text.
    public internal(set) var underline: UInt8 = 0
    /// 2 for a double-width glyph; 0 marks its continuation column.
    public internal(set) var width: UInt8 = 1

    init(foreground: UInt32, background: UInt32) {
        self.foreground = foreground
        self.background = background
    }

    /// A letter of a script without combining marks: two such cells in a row
    /// are always two characters, and their look does not depend on the others.
    public var standsAlone: Bool { Self.standsAlone(glyph) }

    static func standsAlone(_ glyph: UInt32) -> Bool {
        switch glyph {
        case 0x20..<0x300, 0x370..<0x483, 0x48A..<0x530, 0x2500..<0x25A0, 0x4E00..<0xA000: return true
        default: return false
        }
    }

    /// The column after a double-width glyph.
    static func continuation(of cell: TerminalCell) -> TerminalCell {
        var result = cell
        result.glyph = 0
        result.width = 0
        return result
    }
}
