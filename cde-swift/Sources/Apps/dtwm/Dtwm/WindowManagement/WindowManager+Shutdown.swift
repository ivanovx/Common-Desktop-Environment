import CX11
import DtwmCore
import Foundation
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

// Leaving the screen as another window manager expects to find it.
extension WindowManager {
    func requestSignalShutdown() {
        props.sendClientMessage(to: root, window: root, type: known.signalShutdown, data: (1, 0, 0, 0, 0),
                                mask: XEventMask.substructureNotify)
        XFlush(display)
    }

    func shutdown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        saveSession()
        sessionInterop?.close()
        sessionInterop = nil
        notifications?.closeAll()
        systemTray?.changed = {}
        systemTray?.close()
        for managed in windows.values.sorted(by: { $0.client < $1.client }) {
            if windows[managed.client] != nil { unmanage(managed, destroyed: false) }
        }
        for selection in selectionOwners {
            XSetSelectionOwner(display, selection, 0, 0)
        }
        wsmTransport.releaseAll()
        selectionOwners.removeAll()
        XDeleteProperty(display, root, known.netSupported)
        XDeleteProperty(display, root, known.netClientList)
        XDeleteProperty(display, root, known.netClientListStacking)
        XDeleteProperty(display, root, known.netActiveWindow)
        XDeleteProperty(display, root, known.netSupportingWmCheck)
        destroySupportingWindow()
        XSelectInput(display, root, 0)
        XSync(display, 0)
        renderer.close()
    }
}
