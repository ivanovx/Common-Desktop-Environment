import Foundation

/// How a wallpaper covers the screen.
public enum WallpaperMode: String, CaseIterable, Codable, Sendable {
    case fill, fit, stretch, center, tile

    public var title: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        case .stretch: return "Stretch"
        case .center: return "Center"
        case .tile: return "Tile"
        }
    }
}
