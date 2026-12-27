import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
    func handleKeyPress(_ event: XKeyEvent) {
        let modifiers = normalizedButtonModifiers(event.state)
        lastUserTime = event.time
        if let popupMenu {
            let keysym = XKeycodeToKeysym(display, KeyCode(truncatingIfNeeded: event.keycode), 0)
            if keysym == XStringToKeysym("Escape") {
                closePopupMenu()
            } else if keysym == XStringToKeysym("Up") {
                popupMenu.selectNext(backward: true)
            } else if keysym == XStringToKeysym("Down") {
                popupMenu.selectNext(backward: false)
            } else if keysym == XStringToKeysym("Return") || keysym == XStringToKeysym("KP_Enter") {
                if let item = popupMenu.selectedItem() {
                    performPopupItem(item, timestamp: event.time)
                }
            } else if let keyName = XKeysymToString(keysym) {
                let mnemonic = String(cString: keyName)
                if let item = popupMenu.item(acceleratorKey: mnemonic, modifiers: modifiers) {
                    performPopupItem(item, timestamp: event.time)
                } else if mnemonic.count == 1, let item = popupMenu.item(mnemonic: mnemonic) {
                    performPopupItem(item, timestamp: event.time)
                }
            }
            return
        }
        if drag != nil {
            handleConfigurationKey(event)
            return
        }
        let target = activeClient.flatMap { windows[$0] }
        let activeConfiguration = configuration.selecting(
            keyBindings: resources.keyBindings,
            buttonBindings: resources.buttonBindings,
            windowMenu: target?.clientResources.clientWindowMenu ?? resources.windowMenu
        )
        guard let binding = activeConfiguration.keyBindings.first(where: {
            $0.modifiers == modifiers
                && UInt32(XKeysymToKeycode(display, XStringToKeysym($0.key))) == event.keycode
                && matchingContext($0.contexts, managed: target, window: event.window)
        }) else { return }
        execute(binding.action, for: target, timestamp: event.time)
    }

    func handleConfigurationKey(_ event: XKeyEvent) {
        guard var drag, let managed = windows[drag.client] else { return }
        let key = XKeycodeToKeysym(display, KeyCode(truncatingIfNeeded: event.keycode), 0)
        if key == XStringToKeysym("Escape") {
            restoreDragGeometry(drag, managed: managed)
            self.drag = nil
            feedback.hide()
            XUngrabPointer(display, event.time)
            if drag.interactivePlacement { XUngrabKeyboard(display, event.time) }
            return
        }
        if key == XStringToKeysym("Return") {
            commitDragGeometry(drag, managed: managed)
            self.drag = nil
            feedback.hide()
            XUngrabPointer(display, event.time)
            if drag.interactivePlacement { XUngrabKeyboard(display, event.time) }
            return
        }
        if drag.interactivePlacement && key == XStringToKeysym("space") {
            switch drag.mode {
            case .move:
                drag.mode = .resize(ResizeEdges(left: false, right: true, top: false, bottom: true))
                drag.initial = drag.latest
                drag.startRootX = drag.latest.maxX - 1
                drag.startRootY = drag.latest.maxY - 1
                if resources.enableWarp {
                    XWarpPointer(
                        display, 0, root, 0, 0, 0, 0,
                        Int32(drag.startRootX), Int32(drag.startRootY)
                    )
                }
            case .resize:
                drag.mode = .move
                drag.initial = drag.latest
                var rootWindow: Window = 0
                var child: Window = 0
                var rootX: Int32 = 0
                var rootY: Int32 = 0
                var childX: Int32 = 0
                var childY: Int32 = 0
                var mask: UInt32 = 0
                if XQueryPointer(
                    display, root, &rootWindow, &child, &rootX, &rootY,
                    &childX, &childY, &mask
                ) != 0 {
                    drag.startRootX = Int(rootX)
                    drag.startRootY = Int(rootY)
                }
            }
            self.drag = drag
            showFeedback(for: managed, geometry: drag.latest, option: feedbackOption(for: drag.mode))
            return
        }
        let amount = drag.interactivePlacement
            ? (event.state & UInt32(1 << 2) != 0
                ? max(1, Int(XDisplayWidth(display, screen)) / 20)
                : 1)
            : (event.state & UInt32(1 << 2) != 0 ? 20 : 1)
        var x = 0
        var y = 0
        if key == XStringToKeysym("Left") { x = -amount }
        if key == XStringToKeysym("Right") { x = amount }
        if key == XStringToKeysym("Up") { y = -amount }
        if key == XStringToKeysym("Down") { y = amount }
        guard x != 0 || y != 0 else { return }
        let current = resources.moveOpaque ? currentFrameRect(managed) : drag.latest
        switch drag.mode {
        case .move:
            let newRect = FrameRect(
                x: current.x + x,
                y: current.y + y,
                width: current.width,
                height: current.height
            )
            if resources.moveOpaque { applyGeometry(managed, frame: newRect) }
            drag.latest = newRect
            reanchorInteractivePlacement(&drag)
            self.drag = drag
            showFeedback(for: managed, geometry: newRect, option: .move)
        case .resize(let edges):
            let metrics = managed.policy.metrics
            let resized = FrameGeometry.resized(
                from: current,
                deltaX: x,
                deltaY: y,
                edges: edges,
                minimumWidth: managed.sizeConstraints.minimumWidth + metrics.border * 2,
                minimumHeight: managed.sizeConstraints.minimumHeight + metrics.titleHeight + metrics.border * 2
            )
            let constrained = managed.sizeConstraints.constrain(
                width: resized.width - metrics.border * 2,
                height: resized.height - metrics.titleHeight - metrics.border * 2
            )
            let final = FrameRect(
                x: edges.left ? resized.maxX - constrained.width - metrics.border * 2 : resized.x,
                y: edges.top
                    ? resized.maxY - constrained.height - metrics.titleHeight - metrics.border * 2
                    : resized.y,
                width: constrained.width + metrics.border * 2,
                height: constrained.height + metrics.titleHeight + metrics.border * 2
            )
            if resources.moveOpaque {
                managed.clientWidth = constrained.width
                managed.clientHeight = constrained.height
                applyGeometry(managed, frame: final)
                draw(managed)
            }
            drag.latest = final
            reanchorInteractivePlacement(&drag)
            self.drag = drag
            showFeedback(for: managed, geometry: final, option: .resize)
        }
    }

    func passKeyboardEventTo(timestamp: Time) {
        XAllowEvents(display, 3, timestamp == 0 ? lastUserTime : timestamp)
    }
}
