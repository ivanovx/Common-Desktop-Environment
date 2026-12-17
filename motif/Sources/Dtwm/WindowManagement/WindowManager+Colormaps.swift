import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

// ICCCM colormap focus and WM_COLORMAP_WINDOWS tracking.
extension WindowManager {
    func loadColormapWindows(for managed: ManagedWindow) {
        let values = readLongs(
            from: managed.client,
            property: wmColormapWindows,
            type: Atom(33),
            limit: 256
        ).map(Window.init(truncatingIfNeeded:))
        let updated = values.isEmpty ? [managed.client] : values
        updateColormapSubscriptions(for: managed, new: updated)
        managed.colormapWindows = updated
        managed.colormapIndex = min(managed.colormapIndex, managed.colormapWindows.count - 1)
        if colormapFocusClient == managed.client {
            installActiveColormap()
        }
    }

    func updateColormapSubscriptions(
        for managed: ManagedWindow,
        new: [Window]
    ) {
        let previous = managed.observedColormapWindows
        let current = Set(new).subtracting([managed.client])
        var observed = previous.intersection(current)
        for window in previous.subtracting(current) {
            guard let subscription = colormapSubscriptions[window] else { continue }
            if subscription.count > 1 {
                colormapSubscriptions[window] = (subscription.count - 1, subscription.addedMask)
            } else {
                colormapSubscriptions.removeValue(forKey: window)
                guard subscription.addedMask, windows[window] == nil else { continue }
                var attributes = XWindowAttributes()
                if XGetWindowAttributes(display, window, &attributes) != 0 {
                    XSelectInput(display, window, attributes.your_event_mask & ~XEventMask.colormapChange)
                }
            }
        }
        for window in current.subtracting(previous) {
            if let subscription = colormapSubscriptions[window] {
                colormapSubscriptions[window] = (subscription.count + 1, subscription.addedMask)
                observed.insert(window)
                continue
            }
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0 else {
                report("cannot subscribe to colormap changes for window \(window)")
                continue
            }
            let addedMask = attributes.your_event_mask & XEventMask.colormapChange == 0
            if addedMask {
                XSelectInput(display, window, attributes.your_event_mask | XEventMask.colormapChange)
            }
            colormapSubscriptions[window] = (1, addedMask)
            observed.insert(window)
        }
        managed.observedColormapWindows = observed
    }

    func handleColormapNotify(_ event: XColormapEvent) {
        if event.new != 0 { colormapCache[event.window] = event.colormap }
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
            XInstallColormap(display, XDefaultColormap(display, screen))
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
        var installed: Set<Colormap> = []
        for window in windowsInPriorityOrder {
            // Colormaps change only with a ColormapNotify, so each window is
            // queried once instead of on every focus change (a round trip
            // that also raced with windows being destroyed).
            let colormap: Colormap
            if let cached = colormapCache[window] {
                colormap = cached
            } else {
                var attributes = XWindowAttributes()
                guard XGetWindowAttributes(display, window, &attributes) != 0 else { continue }
                colormap = attributes.colormap
                colormapCache[window] = colormap
            }
            guard colormap != 0 else { continue }
            if installed.insert(colormap).inserted {
                XInstallColormap(display, colormap)
            }
        }
        if installed.isEmpty {
            XInstallColormap(display, XDefaultColormap(display, screen))
        }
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
