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

// Pointer and keyboard input, bindings and interactive move/resize.
extension WindowManager {
    func handleButtonPress(_ event: XButtonEvent) {
        lastUserTime = event.time
        if drag?.interactivePlacement == true { return }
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

    func handleMotion(_ event: XMotionEvent) {
        guard var drag, let managed = windows[drag.client] else { return }
        let dx = Int(event.x_root) - drag.startRootX
        let dy = Int(event.y_root) - drag.startRootY
        var resizing = false
        if case .resize = drag.mode { resizing = true }
        guard abs(dx) + abs(dy) >= resources.moveThreshold || resizing else {
            return
        }
        switch drag.mode {
        case .move:
            let position = FrameRect(
                x: drag.initial.x + dx,
                y: drag.initial.y + dy,
                width: drag.initial.width,
                height: drag.initial.height
            )
            if resources.moveOpaque {
                applyGeometry(managed, frame: position)
            }
            drag.latest = position
            self.drag = drag
            showFeedback(for: managed, geometry: position, option: .move)
        case .resize(let edges):
            let metrics = managed.policy.metrics
            let newFrame = FrameGeometry.resized(
                from: drag.initial,
                deltaX: dx,
                deltaY: dy,
                edges: edges,
                minimumWidth: managed.sizeConstraints.minimumWidth + metrics.border * 2,
                minimumHeight: managed.sizeConstraints.minimumHeight + metrics.titleHeight + metrics.border * 2
            )
            let constrained = managed.sizeConstraints.constrain(
                width: newFrame.width - metrics.border * 2,
                height: newFrame.height - metrics.titleHeight - metrics.border * 2
            )
            let width = constrained.width + metrics.border * 2
            let height = constrained.height + metrics.titleHeight + metrics.border * 2
            let x = edges.left ? drag.initial.maxX - width : newFrame.x
            let y = edges.top ? drag.initial.maxY - height : newFrame.y
            let target = FrameRect(x: x, y: y, width: width, height: height)
            if resources.moveOpaque {
                requestOpaqueResize(managed, frame: target, width: constrained.width, height: constrained.height)
            }
            drag.latest = target
            self.drag = drag
            showFeedback(for: managed, geometry: target, option: .resize)
        }
    }

    /// Opaque resize makes the client repaint at every step, which is far
    /// more expensive than the WM's own work. Apply at most ~60 steps per
    /// second; the newest target always wins and the last one is applied on
    /// the timer or on button release.
    func requestOpaqueResize(_ managed: ManagedWindow, frame: FrameRect, width: Int, height: Int) {
        pendingResize = (managed.client, frame, width, height)
        let interval = 1.0 / 60.0
        let elapsed = Date().timeIntervalSince(lastResizeApplied)
        if elapsed >= interval {
            flushPendingResize()
        } else {
            scheduler.scheduleIfIdle("opaque-resize", after: interval - elapsed) { [unowned self] in
                flushPendingResize()
            }
        }
    }

    func flushPendingResize() {
        scheduler.cancel("opaque-resize")
        guard let pending = pendingResize else { return }
        pendingResize = nil
        guard let managed = windows[pending.client] else { return }
        // Back-pressure: while the client is still painting the previous
        // size, keep only the newest target; syncCompleted() applies it.
        guard beginSyncedResize(managed) else {
            pendingResize = pending
            return
        }
        lastResizeApplied = Date()
        managed.clientWidth = pending.width
        managed.clientHeight = pending.height
        applyGeometry(managed, frame: pending.frame)
        draw(managed)
    }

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

    func commitDragGeometry(_ operation: DragOperation, managed: ManagedWindow) {
        guard !resources.moveOpaque else { return }
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, operation.latest.width - metrics.border * 2)
        managed.clientHeight = max(
            1,
            operation.latest.height - metrics.titleHeight - metrics.border * 2
        )
        applyGeometry(managed, frame: operation.latest)
        draw(managed)
    }

    func reanchorInteractivePlacement(_ operation: inout DragOperation) {
        guard operation.interactivePlacement else { return }
        switch operation.mode {
        case .move:
            operation.startRootX = operation.latest.x
            operation.startRootY = operation.latest.y
        case .resize:
            operation.startRootX = operation.latest.maxX - 1
            operation.startRootY = operation.latest.maxY - 1
        }
        operation.initial = operation.latest
        if resources.enableWarp {
            XWarpPointer(
                display, 0, root, 0, 0, 0, 0,
                Int32(operation.startRootX), Int32(operation.startRootY)
            )
        }
    }

    func restoreDragGeometry(_ operation: DragOperation, managed: ManagedWindow) {
        pendingResize = nil
        scheduler.cancel("opaque-resize")
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, operation.origin.width - metrics.border * 2)
        managed.clientHeight = max(
            1,
            operation.origin.height - metrics.titleHeight - metrics.border * 2
        )
        applyGeometry(managed, frame: operation.origin)
        draw(managed)
    }

    func matchingContext(
        _ contexts: MwmContext,
        managed: ManagedWindow?,
        window: Window
    ) -> Bool {
        if window == root {
            if contexts.contains(.root) { return true }
            guard let managed else { return false }
            return managed.minimized
                ? contexts.contains(.icon)
                : contexts.contains(.window)
        }
        guard let managed else { return false }
        if window == managed.client {
            return contexts.contains(.window) || contexts.contains(.client)
        }
        guard window == managed.frame else { return false }
        return contexts.contains(.window) || contexts.contains(.frame)
            || contexts.contains(.title) || contexts.contains(.system)
            || contexts.contains(.minimize) || contexts.contains(.maximize)
            || contexts.contains(.resize)
    }

    func frameContext(for event: XButtonEvent, managed: ManagedWindow) -> MwmContext {
        let x = Int(event.x)
        let y = Int(event.y)
        if let control = managed.layout.control(at: x, y: y), managed.policy.shows(control) {
            switch control {
            case .minimize: return .minimize
            case .maximize: return .maximize
            case .close: return .system
            }
        }
        let metrics = managed.policy.metrics
        if y >= metrics.border, y < metrics.border + metrics.titleHeight { return .title }
        if x < metrics.resizeBorder || x >= managed.layout.frameWidth - metrics.resizeBorder
            || y < metrics.resizeBorder || y >= managed.layout.frameHeight - metrics.resizeBorder {
            return .resize
        }
        return .frame
    }

    func installConfiguredKeyBindings() {
        let ignoredModifiers: [UInt32] = [0, 1 << 1, 1 << 4, (1 << 1) | (1 << 4)]
        var bindings = Set(configuration.keyBindings)
        for menuName in configuration.menus.keys {
            bindings.formUnion(configuration.selecting(
                keyBindings: resources.keyBindings,
                buttonBindings: resources.buttonBindings,
                windowMenu: menuName
            ).keyBindings)
        }
        for binding in bindings {
            let keycode = XKeysymToKeycode(display, XStringToKeysym(binding.key))
            if keycode == 0 {
                report("cannot bind \(binding.key): key is absent from the X11 keyboard map")
                continue
            }
            for ignored in ignoredModifiers {
                XGrabKey(
                    display,
                    Int32(keycode),
                    binding.modifiers | ignored,
                    root,
                    0,
                    1,
                    1
                )
            }
        }
    }

    func installConfiguredButtonBindings() {
        let ignoredModifiers: [UInt32] = [0, 1 << 1, 1 << 4, (1 << 1) | (1 << 4)]
        for binding in configuration.buttonBindings where binding.contexts.contains(.root) {
            let needsRelease = configuration.buttonBindings.contains {
                $0.contexts.contains(.root) && $0.button == binding.button
                    && $0.modifiers == binding.modifiers && $0.kind != .press
            }
            let eventMask = UInt32(
                XEventMask.buttonPress | (needsRelease ? XEventMask.buttonRelease : 0)
            )
            for ignored in ignoredModifiers {
                XGrabButton(
                    display,
                    UInt32(binding.button),
                    binding.modifiers | ignored,
                    root,
                    0,
                    eventMask,
                    1,
                    1,
                    0,
                    0
                )
            }

        }
    }

    func configuredButtonBinding(
        for event: XButtonEvent,
        context: MwmContext,
        kind: MwmButtonEvent = .press
    ) -> MwmButtonBinding? {
        let modifiers = normalizedButtonModifiers(event.state)
        return configuration.buttonBindings.first {
            $0.button == Int(event.button)
                && $0.modifiers == modifiers
                && $0.kind == kind
                && $0.contexts.contains(context)
        }
    }

    func normalizedButtonModifiers(_ state: UInt32) -> UInt32 {
        let ignored = UInt32(
            (1 << 1) | (1 << 4) | (1 << 8) | (1 << 9) | (1 << 10) | (1 << 11) | (1 << 12)
        )
        return state & ~ignored
    }

    func beginConfiguredButtonAction(
        _ event: XButtonEvent,
        context: MwmContext,
        managed: ManagedWindow?
    ) -> Bool {
        let configuredKinds: [MwmButtonEvent] = [.release, .click, .doubleClick]
        guard configuredKinds.contains(where: {
            configuredButtonBinding(for: event, context: context, kind: $0) != nil
        }) else { return false }
        if let binding = configuredButtonBinding(for: event, context: context, kind: .doubleClick),
           let previous = lastButtonClick,
           previous.button == Int(event.button),
           previous.modifiers == normalizedButtonModifiers(event.state),
           previous.window == event.window,
           previous.context == context,
           previous.client == managed?.client,
           UInt32(truncatingIfNeeded: event.time) &- UInt32(truncatingIfNeeded: previous.time)
               <= UInt32(clamping: resources.doubleClickTime) {
            lastButtonClick = nil
            execute(binding.action, for: managed, timestamp: event.time)
            return true
        }
        let requiresUngrab = event.window != root
            && windows[event.window] == nil
            && (clientForFrame[event.window] != nil
                || clientForIcon[event.window] != nil
                || workspaceForIconBox[event.window] != nil)
        if requiresUngrab,
           XGrabPointer(
               display,
               event.window,
               0,
               UInt32(XEventMask.buttonRelease),
               1,
               1,
               0,
               0,
               event.time
           ) != 0 {
            report("cannot track configured button release for window \(event.window)")
            return false
        }
        pendingButtonAction = PendingButtonAction(
            button: Int(event.button),
            modifiers: normalizedButtonModifiers(event.state),
            window: event.window,
            context: context,
            client: managed?.client,
            requiresUngrab: requiresUngrab,
            rootX: Int(event.x_root),
            rootY: Int(event.y_root)
        )
        return true
    }

    func buttonContext(
        for event: XButtonEvent
    ) -> (context: MwmContext, managed: ManagedWindow?)? {
        if event.window == root { return (.root, nil) }
        if let managed = windows[event.window] { return (.client, managed) }
        if let client = clientForFrame[event.window], let managed = windows[client] {
            return (frameContext(for: event, managed: managed), managed)
        }
        if let client = clientForIcon[event.window], let managed = windows[client] {
            return (.icon, managed)
        }
        if let workspace = workspaceForIconBox[event.window],
           let box = iconBoxes[workspace],
           let client = box.client(at: Int(event.y), x: Int(event.x)),
           let managed = windows[client] {
            return (.icon, managed)
        }
        return nil
    }

    func passKeyboardEventTo(timestamp: Time) {
        XAllowEvents(display, 3, timestamp == 0 ? lastUserTime : timestamp)
    }

    func beginInteractiveConfiguration(_ managed: ManagedWindow, resize: Bool) {
        guard resize ? managed.policy.canResize : managed.policy.canMove else { return }
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        guard XQueryPointer(
            display,
            root,
            &rootWindow,
            &child,
            &rootX,
            &rootY,
            &childX,
            &childY,
            &mask
        ) != 0,
              XGrabPointer(
                display,
                root,
                0,
                UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
                1,
                1,
                0,
                0,
                0
              ) == 0 else {
            report("cannot start interactive \(resize ? "resize" : "move")")
            return
        }
        let geometry = currentFrameRect(managed)
        drag = DragOperation(
            client: managed.client,
            mode: resize
                ? .resize(ResizeEdges(left: false, right: true, top: false, bottom: true))
                : .move,
            startRootX: Int(rootX),
            startRootY: Int(rootY),
            origin: geometry,
            initial: geometry,
            latest: geometry
        )
        showFeedback(for: managed, geometry: geometry, option: resize ? .resize : .move)
    }

    func beginInteractivePlacement(_ managed: ManagedWindow) {
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        guard XQueryPointer(
            display, root, &rootWindow, &child, &rootX, &rootY, &childX, &childY, &mask
        ) != 0,
              XGrabPointer(
                display,
                root,
                0,
                UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
                1,
                1,
                0,
                0,
                0
              ) == 0 else {
            report("cannot start interactive window placement")
            return
        }
        guard XGrabKeyboard(display, root, 0, 1, 1, 0) == 0 else {
            XUngrabPointer(display, 0)
            report("cannot grab keyboard for interactive window placement")
            return
        }
        let current = currentFrameRect(managed)
        let proposed = FrameRect(
            x: Int(rootX), y: Int(rootY), width: current.width, height: current.height
        )
        let initial = resources.positionOnScreen ? forceOnScreen(proposed) : proposed
        if resources.moveOpaque { applyGeometry(managed, frame: initial) }
        drag = DragOperation(
            client: managed.client,
            mode: .move,
            startRootX: Int(rootX),
            startRootY: Int(rootY),
            origin: current,
            initial: initial,
            latest: initial,
            interactivePlacement: true
        )
        showFeedback(for: managed, geometry: initial, option: .placement)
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
