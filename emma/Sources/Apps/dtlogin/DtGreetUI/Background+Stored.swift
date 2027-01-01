// Копието на тапета (BackgroundStore) и изнасянето му от името на потребителя.

import DesktopModel
import DtLoginCore
import Foundation
import MotifDesktop
import MotifScreen
import MotifTheme

extension Background {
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

    /// `dtgreet -export-background`: върви от името на потребителя и пише на stdout.
    static func export() -> Int32 {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let background = desktop(home: home)
        let picture = background.picture.flatMap { FileManager.default.contents(atPath: $0) }
        let output = Data(BackgroundSettings(mode: background.mode.rawValue, color: background.color.hex).line.utf8) + (picture ?? Data())
        do { try FileHandle.standardOutput.write(contentsOf: output) } catch { return 1 }
        return 0
    }
}
