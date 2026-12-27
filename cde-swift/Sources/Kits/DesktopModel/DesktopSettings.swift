import Foundation

/// `~/.dt/dtfile/desktop.json`: wallpaper, sort order and icon places.
public struct DesktopSettings: Codable, Equatable, Sendable {
    /// Full path; an empty string means "no picture, only the colour",
    /// nil that the user has not chosen yet.
    public var wallpaper: String?
    public var wallpaperMode = "fill"
    /// 0xRRGGBB shown without or around the picture.
    public var color: UInt32 = 0x3A6EA5
    public var sortOrder = "alphabetical"
    public var icons: [String: DesktopLayout.Cell] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey { case wallpaper, wallpaperMode, color, sortOrder, icons }

    /// Missing keys take their defaults: the file may be older or hand-edited.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        wallpaper = try values.decodeIfPresent(String.self, forKey: .wallpaper)
        wallpaperMode = try values.decodeIfPresent(String.self, forKey: .wallpaperMode) ?? wallpaperMode
        color = try values.decodeIfPresent(UInt32.self, forKey: .color) ?? color
        sortOrder = try values.decodeIfPresent(String.self, forKey: .sortOrder) ?? sortOrder
        icons = try values.decodeIfPresent([String: DesktopLayout.Cell].self, forKey: .icons) ?? icons
    }

    public static func defaultPath(home: String) -> String { home + "/.dt/dtfile/desktop.json" }

    public static func load(from path: String) -> DesktopSettings? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(DesktopSettings.self, from: $0) }
    }

    public func save(to path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
