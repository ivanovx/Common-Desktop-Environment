import CX11
import MotifX11

/// The colormaps of windows, asked for once and then kept up to date by
/// ColormapNotify, and the selections that make the server send it.
final class ColormapTracker {
    private let display: OpaquePointer
    private let standard: Colormap
    private var known: [Window: Colormap] = [:]
    /// Windows of WM_COLORMAP_WINDOWS that are not managed themselves: how
    /// many clients name them, and whether the event mask is ours to undo.
    private var subscriptions: [Window: (count: Int, addedMask: Bool)] = [:]

    init(display: OpaquePointer, screen: Int32) {
        self.display = display
        standard = XDefaultColormap(display, screen)
    }

    func changed(_ window: Window, to colormap: Colormap) { known[window] = colormap }

    func forget(_ windows: [Window]) { windows.forEach { known.removeValue(forKey: $0) } }

    /// Follows the colormaps of `windows` on behalf of `managed`, instead of
    /// those before. Returns the windows that could not be asked. The events of
    /// a managed window are not touched.
    @discardableResult
    func observe(_ windows: [Window], for managed: ManagedWindow, isManaged: (Window) -> Bool) -> [Window] {
        let previous = managed.observedColormapWindows
        let current = Set(windows).subtracting([managed.client])
        for window in previous.subtracting(current) { release(window, keepsMask: isManaged(window)) }
        let failed = current.subtracting(previous).filter { !retain($0) }
        managed.observedColormapWindows = current.subtracting(failed)
        return Array(failed)
    }

    private func retain(_ window: Window) -> Bool {
        if let subscription = subscriptions[window] {
            subscriptions[window] = (subscription.count + 1, subscription.addedMask)
            return true
        }
        guard let mask = attributes(of: window)?.your_event_mask else { return false }
        let addsMask = mask & XEventMask.colormapChange == 0
        if addsMask { XSelectInput(display, window, mask | XEventMask.colormapChange) }
        subscriptions[window] = (1, addsMask)
        return true
    }

    private func release(_ window: Window, keepsMask: Bool) {
        guard let subscription = subscriptions[window] else { return }
        guard subscription.count == 1 else {
            subscriptions[window] = (subscription.count - 1, subscription.addedMask)
            return
        }
        subscriptions.removeValue(forKey: window)
        guard subscription.addedMask, !keepsMask, let mask = attributes(of: window)?.your_event_mask else { return }
        XSelectInput(display, window, mask & ~XEventMask.colormapChange)
    }

    /// Installs the colormaps of `windows`, the most important last; the
    /// standard one when there is none.
    func install(_ windows: [Window]) {
        var installed: Set<Colormap> = []
        for window in windows {
            guard let colormap = colormap(of: window), colormap != 0, installed.insert(colormap).inserted else { continue }
            XInstallColormap(display, colormap)
        }
        if installed.isEmpty { XInstallColormap(display, standard) }
    }

    private func colormap(of window: Window) -> Colormap? {
        if let colormap = known[window] { return colormap }
        let colormap = attributes(of: window)?.colormap
        known[window] = colormap
        return colormap
    }

    private func attributes(of window: Window) -> XWindowAttributes? {
        var attributes = XWindowAttributes()
        return XGetWindowAttributes(display, window, &attributes) != 0 ? attributes : nil
    }
}
