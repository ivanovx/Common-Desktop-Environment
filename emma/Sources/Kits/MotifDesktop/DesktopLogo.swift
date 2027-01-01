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
    /// The logo of Swift: the bird and the name, and the bird alone. Both in
    /// their own colors, for `picture`.
    case swift = "swift-logo.svg", swiftIcon = "swift-icon.svg"

    public func load(from directories: [String]) -> VectorArtwork? {
        for directory in directories {
            guard let text = try? String(contentsOfFile: directory + "/" + rawValue, encoding: .utf8) else { continue }
            if let artwork = VectorArtwork(svg: text) { return artwork }
        }
        return nil
    }

    /// The logo in its colors, fitted into a square of `size` logical pixels.
    /// The caller owns the surface.
    public func picture(from directories: [String], size: Int) -> OpaquePointer? {
        directories.lazy.map { $0 + "/" + rawValue }.first { FileManager.default.fileExists(atPath: $0) }
            .flatMap { DesktopIconCache.decode($0, size: size) }
    }

    /// The Launch button as the user wants it; the text where the emblem
    /// is not installed.
    public static func launchButton(_ face: LaunchButtonFace, directories: [String]) -> LaunchButtonContent {
        let logo = face == .text ? nil : emblem.load(from: directories)
        return LaunchButtonContent(label: face == .icon && logo != nil ? nil : "Launch", logo: logo)
    }
}
