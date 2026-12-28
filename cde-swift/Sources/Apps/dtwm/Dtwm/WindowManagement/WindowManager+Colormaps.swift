import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// ICCCM colormap focus and WM_COLORMAP_WINDOWS tracking.
extension WindowManager {
    func loadColormapWindows(for managed: ManagedWindow) {
        let values = props.readLongs(
            from: managed.client,
            property: known.wmColormapWindows,
            type: Atom(33),
            limit: 256
        ).map(Window.init(truncatingIfNeeded:))
        let updated = values.isEmpty ? [managed.client] : values
        for window in colormaps.observe(updated, for: managed, isManaged: { windows[$0] != nil }) {
            report("cannot subscribe to colormap changes for window \(window)")
        }
        managed.colormapWindows = updated
        managed.colormapIndex = min(managed.colormapIndex, managed.colormapWindows.count - 1)
        if colormapFocusClient == managed.client {
            installActiveColormap()
        }
    }

    func handleColormapNotify(_ event: XColormapEvent) {
        if event.new != 0 { colormaps.changed(event.window, to: event.colormap) }
        guard let colormapFocusClient, let managed = windows[colormapFocusClient],
              managed.colormapWindows.contains(event.window) || event.window == managed.client else {
            return
        }
        installActiveColormap()
    }

    var colormapFocusClient: Window? {
        focusConfiguration.colormap == .pointer ? pointerColormapClient : activeClient
    }

    func installActiveColormap() {
        guard let colormapFocusClient, let managed = windows[colormapFocusClient],
              !managed.minimized, isVisible(managed) else {
            colormaps.install([])
            return
        }
        let windowsInPriorityOrder: [Window]
        if managed.colormapWindows.isEmpty {
            windowsInPriorityOrder = [managed.client]
        } else {
            // Match WmColormap.c: install windows before the selected index,
            // then wrap from the end back through the selected window.
            let start = min(max(0, managed.colormapIndex), managed.colormapWindows.count - 1)
            windowsInPriorityOrder = Array(managed.colormapWindows[..<start].reversed())
                + Array(managed.colormapWindows[start...].reversed())
        }
        colormaps.install(windowsInPriorityOrder)
    }

    func cycleColormap(for managed: ManagedWindow, backward: Bool) {
        guard !managed.colormapWindows.isEmpty else { return }
        let count = managed.colormapWindows.count
        managed.colormapIndex = (managed.colormapIndex + (backward ? count - 1 : 1)) % count
        if colormapFocusClient == managed.client {
            installActiveColormap()
        }
    }
}
