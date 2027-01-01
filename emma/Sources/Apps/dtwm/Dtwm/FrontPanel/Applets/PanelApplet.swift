import EDSGeometry
import DtPanelCore
import Foundation
import MotifGraphics

/// A part of the panel that shows the state of something and changes it:
/// the clock, the keyboard language, the network, ...
protocol PanelApplet: AnyObject {
    /// Stable name: settings keys, the order in the panel.
    var id: String { get }
    /// Its name in the menus.
    var title: String { get }
    /// False when the computer has nothing for it to show (no Wi-Fi card).
    var isAvailable: Bool { get }
    /// How often `refresh` must run; nil when something else tells it.
    var refreshInterval: TimeInterval? { get }

    /// Width in the panel, measured with `context`.
    func width(_ context: OpaquePointer) -> Int
    func draw(_ context: OpaquePointer, _ rect: PixelRect)
    /// Reads the state again; true when it looks different.
    func refresh() -> Bool
    /// The left mouse button.
    func activate()
    /// The wheel; true when handled.
    func scroll(up: Bool) -> Bool
    /// Its own rows of the settings menu.
    func menu() -> [AppletMenuItem]
}

extension PanelApplet {
    var refreshInterval: TimeInterval? { nil }
    func scroll(up: Bool) -> Bool { false }
}
