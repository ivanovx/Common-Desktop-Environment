import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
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

    /// Root bindings listen on the root window like C mwm. A passive grab
    /// there would activate before every window below it and take the button
    /// away from all panels and popups this manager does not own.
    func installConfiguredButtonBindings() {
        guard configuration.buttonBindings.contains(where: { $0.contexts.contains(.root) }) else { return }
        var attributes = XWindowAttributes()
        guard XGetWindowAttributes(display, root, &attributes) != 0 else { return }
        XSelectInput(display, root,
                     attributes.your_event_mask | XEventMask.buttonPress | XEventMask.buttonRelease)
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
}
