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

    /// The column after a double-width glyph.
    static func continuation(of cell: TerminalCell) -> TerminalCell {
        var result = cell
        result.glyph = 0
        result.width = 0
        return result
    }
}

/// The glyphs made of more than one scalar (accents, flags, ZWJ emoji).
/// They are few; each distinct one is kept once.
struct ClusterTable: Sendable {
    /// No real text comes near; it bounds what a hostile program can fill.
    private static let limit = 65_536
    private var clusters: [String] = []
    private var indices: [String: UInt32] = [:]

    /// The glyph for `text`, or nil when the table is full.
    mutating func glyph(for text: String) -> UInt32? {
        if let index = indices[text] { return index | TerminalCell.clusterFlag }
        guard clusters.count < Self.limit else { return nil }
        let index = UInt32(clusters.count)
        clusters.append(text)
        indices[text] = index
        return index | TerminalCell.clusterFlag
    }

    func text(_ glyph: UInt32) -> String {
        if glyph & TerminalCell.clusterFlag != 0 { return clusters[Int(glyph & ~TerminalCell.clusterFlag)] }
        guard glyph != 0, let scalar = UnicodeScalar(glyph) else { return "" }
        return String(Character(scalar))
    }
}
