import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Pointer and keyboard input, bindings and interactive move/resize.
extension WindowManager {
    func handleButtonPress(_ event: XButtonEvent) {
        lastUserTime = event.time
        if drag?.interactivePlacement == true { return }
        // A button the panel itself ignores propagates to the root window.
        if event.window == root, externalDocks.contains(event.subwindow) { return }
        if replayedButtonEvent, resources.rootButtonClick, event.window == root,
           let binding = configuredButtonBinding(for: event, context: .root),
           case .postRootMenu = binding.action {
            return
        }
        if modalGrabWindows.contains(event.window) {
            let client = clientForFrame[event.window] ?? event.window
            if let requested = windows[client] {
                let modal = focusTarget(allowing: requested)
                activate(modal, timestamp: event.time)
            }
            XAllowEvents(display, 0, event.time)
            return
        }
        if event.window == root,
           let binding = configuredButtonBinding(for: event, context: .root) {
            execute(binding.action, for: nil, timestamp: event.time)
            return
        }
        if event.window == root, beginConfiguredButtonAction(event, context: .root, managed: nil) {
            return
        }
        if let managed = windows[event.window] {
            activate(managed, timestamp: event.time)
            if let binding = configuredButtonBinding(for: event, context: .client) {
                execute(binding.action, for: managed, timestamp: event.time)
                XAllowEvents(display, 0, event.time)
                return
            }
            if beginConfiguredButtonAction(event, context: .client, managed: managed) {
                XAllowEvents(display, 0, event.time)
                return
            }
            XAllowEvents(display, 2, event.time)
            return
        }
        if let client = clientForIcon[event.window], let managed = windows[client] {
            activate(managed, timestamp: event.time)
            if let binding = configuredButtonBinding(for: event, context: .icon) {
                execute(binding.action, for: managed, timestamp: event.time)
                return
            }
            if beginConfiguredButtonAction(event, context: .icon, managed: managed) { return }
            if event.button == 1 { restore(managed) }
            return
        }
        guard let client = clientForFrame[event.window], let managed = windows[client] else { return }
        activate(managed, timestamp: event.time)
        // The frame's close control is a window-scoped action. Give it
        // priority over generic `system`/`frame` button bindings so a custom
        // Btn1Down binding such as f.quit_mwm cannot turn the X button into a
        // session or window-manager exit.
        if event.button == 1,
           managed.policy.canClose,
           managed.layout.control(at: Int(event.x), y: Int(event.y)) == .close {
            if pendingButtonAction?.requiresUngrab == true {
                XUngrabPointer(display, event.time)
            }
            pendingButtonAction = nil
            lastButtonClick = nil
            guard XGrabPointer(
                display, event.window, 0, UInt32(XEventMask.buttonRelease),
                1, 1, 0, 0, event.time
            ) == 0 else { return }
            pressedControl = (client, .close)
            draw(managed, pressed: .close)
            return
        }
        let context = frameContext(for: event, managed: managed)
        if let binding = configuredButtonBinding(for: event, context: context) {
            execute(binding.action, for: managed, timestamp: event.time)
            if case .raise = binding.action, event.button == 1 {
                // Continue into the built-in title-bar click handling after raise.
            } else {
                return
            }
        }
        if beginConfiguredButtonAction(event, context: context, managed: managed) {
            return
        }
        guard event.button == 1 else { return }

        let x = Int(event.x)
        let y = Int(event.y)
        if let control = managed.layout.control(at: x, y: y), managed.policy.shows(control) {
            pressedControl = (client, control)
            draw(managed, pressed: control)
            return
        }

        let geometry = currentFrameRect(managed)
        let metrics = managed.policy.metrics
        let edges = managed.policy.hasResizeHandles && managed.policy.canResize
            ? resizeEdges(x: x, y: y, width: geometry.width, height: geometry.height, border: metrics.resizeBorder)
            : ResizeEdges(left: false, right: false, top: false, bottom: false)
        let mode: DragOperation.Mode
        if edges.left || edges.right || edges.top || edges.bottom {
            mode = .resize(edges)
        } else if managed.policy.canMove && managed.policy.hasTitle && y < metrics.border + metrics.titleHeight {
            mode = .move
        } else {
            return
        }

        if XGrabPointer(
            display,
            event.window,
            0,
            UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
            1,
            1,
            0,
            0,
            0
        ) == 0 {
            drag = DragOperation(
                client: client,
                mode: mode,
                startRootX: Int(event.x_root),
                startRootY: Int(event.y_root),
                origin: geometry,
                initial: geometry,
                latest: geometry
            )
            showFeedback(for: managed, geometry: geometry, option: feedbackOption(for: mode))
        }
    }

    func handleButtonRelease(_ event: XButtonEvent) {
        if let drag {
            flushPendingResize()
            if let managed = windows[drag.client] { commitDragGeometry(drag, managed: managed) }
            self.drag = nil
            feedback.hide()
            XUngrabPointer(display, 0)
            if drag.interactivePlacement { XUngrabKeyboard(display, 0) }
            repairPointerFocus()
            return
        }
        // Complete the close control before generic release/click bindings.
        // This keeps stale or user-defined `system` bindings from changing
        // the meaning of the X button on release.
        if let pressedControl, pressedControl.control == .close {
            self.pressedControl = nil
            XUngrabPointer(display, event.time)
            guard let managed = windows[pressedControl.client] else { return }
            draw(managed)
            guard managed.layout.control(at: Int(event.x), y: Int(event.y)) == .close else { return }
            requestClose(managed)
            return
        }
        if let pending = pendingButtonAction, pending.button == Int(event.button) {
            pendingButtonAction = nil
            if pending.requiresUngrab { XUngrabPointer(display, event.time) }
            guard pending.modifiers == normalizedButtonModifiers(event.state),
                  pending.window == event.window,
                  let context = buttonContext(for: event),
                  context.context == pending.context,
                  context.managed?.client == pending.client else { return }
            let managed = pending.client.flatMap { windows[$0] }
            if let binding = configuredButtonBinding(
                for: event, context: pending.context, kind: .release
            ) {
                execute(binding.action, for: managed, timestamp: event.time)
            }
            guard abs(Int(event.x_root) - pending.rootX) <= resources.moveThreshold,
                  abs(Int(event.y_root) - pending.rootY) <= resources.moveThreshold else {
                lastButtonClick = nil
                return
            }
            if let binding = configuredButtonBinding(
                for: event, context: pending.context, kind: .click
            ) {
                execute(binding.action, for: managed, timestamp: event.time)
            }
            if configuredButtonBinding(
                for: event, context: pending.context, kind: .doubleClick
            ) != nil {
                lastButtonClick = ButtonClickRecord(
                    button: pending.button,
                    modifiers: pending.modifiers,
                    window: pending.window,
                    context: pending.context,
                    client: pending.client,
                    time: event.time
                )
            }
        }
        guard let pressedControl else { return }
        self.pressedControl = nil
        guard let managed = windows[pressedControl.client] else { return }
        draw(managed)
        guard let released = managed.layout.control(at: Int(event.x), y: Int(event.y)),
              released == pressedControl.control else { return }
        switch released {
        case .close:
            requestClose(managed)
        case .maximize:
            toggleMaximize(managed)
        case .minimize:
            minimize(managed)
        }
    }

    func sameButtonEvent(_ left: XButtonEvent, _ right: XButtonEvent) -> Bool {
        left.type == right.type && left.send_event == right.send_event
            && left.window == right.window && left.root == right.root
            && left.subwindow == right.subwindow && left.time == right.time
            && left.x == right.x && left.y == right.y
            && left.x_root == right.x_root && left.y_root == right.y_root
            && left.state == right.state && left.button == right.button
            && left.same_screen == right.same_screen
    }
}
