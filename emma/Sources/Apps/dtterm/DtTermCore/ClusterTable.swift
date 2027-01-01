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
