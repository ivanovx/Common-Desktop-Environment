/// How many colours the desktop takes (resource `colorUse`).
public enum ColorUse: String, CaseIterable, Sendable {
    case high = "HIGH_COLOR", medium = "MEDIUM_COLOR", low = "LOW_COLOR", blackWhite = "B_W", standard = "DEFAULT"

    public init(resource: String?) { self = resource.flatMap { ColorUse(rawValue: $0.uppercased()) } ?? .standard }

    public var title: String {
        switch self {
        case .high: "More Colors for Desktop"
        case .medium: "More Colors for Applications"
        case .low: "Most Colors for Applications"
        case .blackWhite: "Black and White"
        case .standard: "Default"
        }
    }

    /// Colours of the palette in use. The colour server takes medium by default.
    public var colorCount: Int {
        switch self {
        case .high: 8
        case .medium, .standard: 4
        case .low, .blackWhite: 2
        }
    }

    /// The colour that windows get.
    public var primary: Int { self == .high ? 4 : 1 }
}
