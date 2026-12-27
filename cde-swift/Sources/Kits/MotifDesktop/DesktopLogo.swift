import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

/// The logos of the desktop, found among its icons: a file of the same name
/// in ~/.dt/icons takes the place of an installed one.
public enum DesktopLogo: String, Sendable {
    /// The emblem alone.
    case emblem = "emma-emblem-white.svg"
    /// The emblem and the name in one line.
    case line = "emma-logo-line-white.svg"

    public func load(from directories: [String]) -> VectorArtwork? {
        for directory in directories {
            guard let text = try? String(contentsOfFile: directory + "/" + rawValue, encoding: .utf8) else { continue }
            if let artwork = VectorArtwork(svg: text) { return artwork }
        }
        return nil
    }

    /// The Launch button as the user wants it; the text where the emblem
    /// is not installed.
    public static func launchButton(_ face: LaunchButtonFace, directories: [String]) -> LaunchButtonContent {
        let logo = face == .text ? nil : emblem.load(from: directories)
        return LaunchButtonContent(label: face == .icon && logo != nil ? nil : "Launch", logo: logo)
    }
}
