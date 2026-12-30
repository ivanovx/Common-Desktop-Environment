import DesktopModel
import Foundation
import MotifDesktop
import MotifTheme

/// The wallpaper behind the dialog of a `ScreenWindow`.
public struct Background {
    public var picture: String?
    public var mode: WallpaperMode
    public var color: RGBColor
    /// Uses the scaled picture that the desktop of this user has on the disk.
    var isCached = false

    public init(picture: String?, mode: WallpaperMode, color: RGBColor) {
        (self.picture, self.mode, self.color) = (picture, mode, color)
    }

    /// The first default picture that is there.
    public static func defaultPicture(home: String?) -> String? {
        let top = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"]
        return DesktopFolder.wallpaperDirectories(home: home ?? "/nonexistent", installationTop: top)
            .map { $0 + "/default.jpg" }.first { FileManager.default.isReadableFile(atPath: $0) }
    }

    /// What the user has chosen for the desktop.
    public static func desktop(home: String) -> Background {
        let settings = DesktopSettings.load(from: DesktopSettings.defaultPath(home: home)) ?? DesktopSettings()
        // An empty path means none, only the colour.
        let path = settings.wallpaper ?? defaultPicture(home: home) ?? ""
        var background = Background(picture: path.isEmpty ? nil : path, mode: WallpaperMode(rawValue: settings.wallpaperMode) ?? .fill,
                                    color: RGBColor(hex: settings.color))
        background.isCached = true
        return background
    }

    /// The caller destroys the surface.
    func surface(width: Int, height: Int) -> OpaquePointer? {
        (isCached ? WallpaperCache.wallpaper(picture, mode: mode, color: color, width: width, height: height) : nil)
            ?? DesktopImage.wallpaper(picture, mode: mode, color: color, width: width, height: height)
    }
}
