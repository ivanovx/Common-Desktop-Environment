/// How much larger or smaller than designed the text is drawn: the text size
/// of the Control Panel.
///
/// Layouts keep their places, so the sizes go only as far as the lines and
/// buttons have room. Set by `DisplayScale.configure`, before the first text.
public enum TextScale {
    /// The resource with the percent, e.g. "Eds.textScale: 110".
    public static let resource = "Eds.textScale"
    public static let percents = [90, 100, 110, 125]
    /// Normal, or what the resources say.
    nonisolated(unsafe) public private(set) static var percent = 100
    nonisolated(unsafe) public private(set) static var factor = 1.0

    public static func set(percent new: Int) {
        percent = min(max(new, percents[0]), percents[percents.count - 1])
        factor = Double(percent) / 100
    }

    static func configure(resources: String) {
        set(percent: ResourceLine.number(resource, in: resources).map { Int(min($0, 1000)) } ?? 100)
    }

    /// Xft.dpi for `percent`, from the one in use (nil: not set), so that
    /// GTK, Qt and the browsers follow. It never passes the limit at which
    /// `DisplayScale` changes: only the text shall grow.
    public static func dotsPerInch(current: Double?, oldPercent: Int, percent: Int, displayFactor: Int) -> Int {
        let normal = (current ?? Double(96 * displayFactor)) * 100 / Double(max(1, oldPercent))
        let wanted = Int((normal * Double(percent) / 100).rounded())
        return displayFactor > 1 ? max(168, wanted) : min(167, wanted)
    }

    public static func dotsPerInch(in resources: String) -> Double? { ResourceLine.number("Xft.dpi", in: resources) }
}
