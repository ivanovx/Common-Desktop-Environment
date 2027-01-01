import CX11

/// The windows that belong to the desktop and get no frame.
struct DesktopWindows {
    enum Kind {
        /// _NET_WM_WINDOW_TYPE_DOCK, kept above windows.
        case dock
        /// _NET_WM_WINDOW_TYPE_DESKTOP, kept below every window.
        case background
        case other
    }

    private(set) var all: Set<Window> = []
    private(set) var docks: Set<Window> = []
    private(set) var backgrounds: Set<Window> = []

    func contains(_ window: Window) -> Bool { all.contains(window) }

    mutating func insert(_ window: Window, as kind: Kind) {
        all.insert(window)
        switch kind {
        case .dock: docks.insert(window)
        case .background: backgrounds.insert(window)
        case .other: break
        }
    }

    /// False when it was not one of them.
    mutating func remove(_ window: Window) -> Bool {
        docks.remove(window)
        backgrounds.remove(window)
        return all.remove(window) != nil
    }
}
