// Фонът на екрана: копието на тапета (BackgroundStore) и изнасянето му от
// името на потребителя.

import DesktopModel
import CCairo
import DtLoginCore
import Foundation
import MotifDesktop
import MotifTheme

struct Background {
    var picture: String?
    var mode: WallpaperMode
    var color: RGBColor

    /// Първата картина по подразбиране, която я има.
    static func defaultPicture(home: String?) -> String? {
        let top = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"]
        return DesktopFolder.wallpaperDirectories(home: home ?? "/nonexistent", installationTop: top)
            .map { $0 + "/default.jpg" }.first { FileManager.default.isReadableFile(atPath: $0) }
    }

    /// Тапетът на последния влязъл потребител или този по подразбиране.
    static func stored(in directory: String?) -> Background {
        let defaults = DesktopSettings()
        if let directory,
           let line = FileManager.default.contents(atPath: directory + "/" + BackgroundStore.settingsName),
           let settings = BackgroundSettings(String(decoding: line, as: UTF8.self)) {
            let path = directory + "/" + BackgroundStore.imageName
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
            return Background(picture: size > 0 ? path : nil, mode: WallpaperMode(rawValue: settings.mode) ?? .fill,
                              color: RGBColor(hex: settings.color))
        }
        return Background(picture: defaultPicture(home: nil), mode: .fill, color: RGBColor(hex: defaults.color))
    }

    func surface(width: Int, height: Int) -> OpaquePointer? {
        DesktopImage.wallpaper(picture, mode: mode, color: color, width: width, height: height)
    }

    /// `dtgreet -export-background`: върви от името на потребителя и пише на stdout.
    static func export() -> Int32 {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let settings = DesktopSettings.load(from: DesktopSettings.defaultPath(home: home)) ?? DesktopSettings()
        let path = settings.wallpaper ?? defaultPicture(home: home) ?? ""
        let mode = WallpaperMode(rawValue: settings.wallpaperMode) ?? .fill
        let picture = path.isEmpty ? nil : FileManager.default.contents(atPath: path)
        let output = Data(BackgroundSettings(mode: mode.rawValue, color: settings.color).line.utf8) + (picture ?? Data())
        do { try FileHandle.standardOutput.write(contentsOf: output) } catch { return 1 }
        return 0
    }
}
