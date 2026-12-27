/// Sizes for the three classes of screen (`_DtGetDisplayResolution`).
public struct HelloMetrics: Equatable, Sendable {
    public var fontSize: Double, offset: Int, box: Int

    public init(screenWidth: Int) {
        self = screenWidth <= 800 ? .init(17, 25, 4) : screenWidth < 1176 ? .init(21, 50, 6) : .init(28, 125, 8)
    }

    private init(_ fontSize: Double, _ offset: Int, _ box: Int) { (self.fontSize, self.offset, self.box) = (fontSize, offset, box) }

    /// The size in an XLFD ("-dt-interface user-medium-r-normal-l*-*-*-*...")
    /// or a plain number; nil keeps the default.
    public static func size(ofFont name: String) -> Double? {
        if let number = Double(name) { return number > 0 ? number : nil }
        let fields = name.split(separator: "-", omittingEmptySubsequences: false)
        guard fields.count > 8 else { return nil }
        if let pixels = Double(fields[7]), pixels > 0 { return pixels }
        return Double(fields[8]).flatMap { $0 > 0 ? $0 * 100 / 720 : nil }
    }
}
