import DtPanelCore
import Foundation

/// The X keyboard as the applet needs it (XKB, in the window manager).
struct KeyboardBackend {
    /// The active group: the index of the layout in use.
    let group: () -> Int
    let lockGroup: (Int) -> Void
    /// The layouts and options the server has now.
    let setup: () -> KeyboardSetup
}
