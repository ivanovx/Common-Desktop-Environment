import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Keyboard focus policy, activation and pointer-focus timing.
extension WindowManager {
    func activate(_ managed: ManagedWindow, timestamp: Time = 0, raise: Bool = true) {
        let activationTarget = focusTarget(allowing: managed)
        guard activationTarget === managed else {
            activateModal(activationTarget, timestamp: timestamp)
            return
        }
        guard canReceiveFocus(managed) else { return }
        let leader = transientLeader(of: managed)
        if let workspace = leader.workspace, workspace != workspaces.current {
            selectWorkspace(workspace, activateVisible: false)
        }
        _ = deiconify(leader)
        markActive(managed)
        focusPriority &+= 1
        managed.focusPriority = focusPriority
        if raise { raiseTransientFamily(managed) }
        giveFocus(to: managed, timestamp: timestamp)
        installModalGrab()
        if focusConfiguration.colormap == .keyboard {
            installActiveColormap()
        }
        draw(managed)
        props.writeWindows([managed.client], to: root, property: known.netActiveWindow)
        invalidateFrontPanel()
    }

    func activateModal(_ managed: ManagedWindow, timestamp: Time) {
        guard canReceiveFocus(managed) else { return }
        if managed.minimized {
            showMembers(ofTree: transientLeader(of: managed))
        }
        markActive(managed)
        raiseTransientFamily(managed)
        giveFocus(to: managed, timestamp: timestamp)
        installModalGrab()
        draw(managed)
        props.writeWindows([managed.client], to: root, property: known.netActiveWindow)
    }

    /// `managed` is the active window and the one before is not.
    private func markActive(_ managed: ManagedWindow) {
        if let activeClient, let previous = windows[activeClient], previous !== managed {
            previous.active = false
            draw(previous)
        }
        activeClient = managed.client
        managed.active = true
    }

    private func giveFocus(to managed: ManagedWindow, timestamp: Time) {
        if clientAcceptsInput(managed.client) {
            // Without an event of its own (a newly mapped window) the time
            // must be "now": the desktop and other clients take the focus
            // without the WM seeing it, and the server ignores older times.
            XSetInputFocus(display, managed.client, 1, timestamp)
        }
        if supportsProtocol(known.wmTakeFocus, client: managed.client) {
            sendProtocol(known.wmTakeFocus, to: managed.client, timestamp: timestamp == 0 ? lastUserTime : timestamp)
        }
    }

    /// WM_PROTOCOLS membership. Managed clients use a cache that
    /// handleProperty clears on PropertyNotify(WM_PROTOCOLS), so focus and
    /// close handling do not block on an X round trip per call.
    func supportsProtocol(_ protocolAtom: Atom, client: Window) -> Bool {
        if let managed = windows[client] {
            if managed.cachedProtocols == nil { managed.cachedProtocols = fetchProtocols(client) }
            return managed.cachedProtocols?.contains(protocolAtom) == true
        }
        return fetchProtocols(client).contains(protocolAtom)
    }

    private func fetchProtocols(_ client: Window) -> [Atom] {
        var protocols: UnsafeMutablePointer<Atom>?
        var count: Int32 = 0
        guard props.mayHave(known.wmProtocols, on: client),
              XGetWMProtocols(display, client, &protocols, &count) != 0 else { return [] }
        defer { if let protocols { XFree(protocols) } }
        guard let protocols else { return [] }
        return (0..<Int(count)).map { protocols[$0] }
    }

    func clientAcceptsInput(_ client: Window) -> Bool {
        if let managed = windows[client] {
            if let cached = managed.cachedAcceptsInput { return cached }
            let accepts = fetchAcceptsInput(client)
            managed.cachedAcceptsInput = accepts
            return accepts
        }
        return fetchAcceptsInput(client)
    }

    private func fetchAcceptsInput(_ client: Window) -> Bool {
        guard props.mayHave(XPredefinedAtom.wmHints, on: client),
              let hints = XGetWMHints(display, client) else { return true }
        defer { XFree(hints) }
        return Int(hints.pointee.flags) & 1 == 0 || hints.pointee.input != 0
    }

    func canReceiveFocus(_ managed: ManagedWindow) -> Bool {
        clientAcceptsInput(managed.client) || supportsProtocol(known.wmTakeFocus, client: managed.client)
    }

    func repairActiveFocusIfNeeded(_ managed: ManagedWindow) {
        guard activeClient == managed.client, !canReceiveFocus(managed) else { return }
        managed.active = false
        activeClient = nil
        XDeleteProperty(display, root, known.netActiveWindow)
        XSetInputFocus(display, root, 1, 0)
        draw(managed)
        if let next = bestPreviousFocus(excluding: [managed.client]) {
            activate(next)
        } else {
            installActiveColormap()
        }
    }

    func reconcileActiveWindow() {
        guard let activeClient, let active = windows[activeClient], !isVisible(active) else { return }
        active.active = false
        self.activeClient = nil
        XDeleteProperty(display, root, known.netActiveWindow)
        XSetInputFocus(display, root, 1, 0)
        if let next = bestPreviousFocus(excluding: []) {
            activate(next)
        } else {
            installActiveColormap()
        }
    }

    func focusTarget(allowing requested: ManagedWindow) -> ManagedWindow {
        guard hasModalWindow else { return requested }
        if let systemModal = windowOrder.reversed().compactMap({ windows[$0] }).first(where: {
            $0.policy.inputMode == .systemModal && !$0.minimized && isVisible($0) && canReceiveFocus($0)
        }) {
            if transientTree(of: systemModal).contains(where: { $0.client == requested.client }) {
                return requested
            }
            return systemModal
        }

        let requestedLeader = transientLeader(of: requested)
        let requestedTree = Set(transientTree(of: requestedLeader).map(\.client))
        let modalWindows = windowOrder.reversed().compactMap { windows[$0] }.filter {
            requestedTree.contains($0.client)
                && !$0.minimized
                && isVisible($0)
                && canReceiveFocus($0)
                && ($0.policy.inputMode == .primaryApplicationModal
                    || $0.policy.inputMode == .fullApplicationModal)
        }
        for modal in modalWindows {
            if modal.policy.inputMode == .fullApplicationModal {
                let allowed = Set(transientTree(of: modal).map(\.client))
                if !allowed.contains(requested.client) { return modal }
            } else {
                var ancestor = modal.transientFor
                var visited: Set<Window> = [modal.client]
                while let client = ancestor, visited.insert(client).inserted {
                    if client == requested.client { return modal }
                    ancestor = windows[client]?.transientFor
                }
            }
        }
        return requested
    }

    func bestPreviousFocus(excluding excluded: Set<Window>) -> ManagedWindow? {
        let candidates = windows.values.filter {
            !$0.minimized
                && isVisible($0)
                && canReceiveFocus($0)
                && !excluded.contains($0.client)
                && focusTarget(allowing: $0) === $0
        }
        return candidates.max { $0.focusPriority < $1.focusPriority }
    }

    func installClientButtonGrabs(_ client: Window) {
        XGrabButton(
            display, 1, 1 << 15, client, 0,
            UInt32(XEventMask.buttonPress | XEventMask.buttonRelease), 0, 1, 0, 0
        )
        for button in Set(configuration.buttonBindings.filter {
            $0.button != 1 && !$0.contexts.intersection([.window, .client]).isEmpty
        }.map(\.button)) {
            XGrabButton(
                display, UInt32(button), 1 << 15, client, 0,
                UInt32(XEventMask.buttonPress | XEventMask.buttonRelease), 0, 1, 0, 0
            )
        }
    }

    /// Without one, which is nearly always, every window may have the focus.
    private var hasModalWindow: Bool {
        windows.values.contains { $0.policy.inputMode != .modeless }
    }

    func installModalGrab() {
        let anyModifier = UInt32(1 << 15)
        for window in modalGrabWindows {
            XUngrabButton(display, 0, anyModifier, window)
            if windows[window] != nil { installClientButtonGrabs(window) }
        }
        modalGrabWindows.removeAll()
        guard hasModalWindow else { return }
        for candidate in windows.values where isVisible(candidate) && !candidate.minimized
            && focusTarget(allowing: candidate) !== candidate {
            for window in [candidate.frame, candidate.client] {
                XGrabButton(
                    display, 0, anyModifier, window, 0,
                    UInt32(XEventMask.buttonPress), 1, 1, 0, 0
                )
                modalGrabWindows.insert(window)
            }
        }
    }

    func repairPointerFocus() {
        guard focusConfiguration.keyboard == .pointer || focusConfiguration.colormap == .pointer else {
            return
        }
        guard let pointer = XPointer(display: display, root: root) else { return }
        let client = clientForFrame[pointer.child] ?? pointer.child
        let managed = windows[client]
        if focusConfiguration.colormap == .pointer {
            pointerColormapClient = managed?.client
            installActiveColormap()
        }
        if focusConfiguration.keyboard == .pointer, let managed {
            activate(managed, timestamp: lastUserTime)
        }
    }

    func cycleFocus(
        backward: Bool,
        timestamp: Time,
        group: MwmWindowGroup = .default
    ) {
        if windows.values.contains(where: {
            $0.policy.inputMode == .systemModal && !$0.minimized && isVisible($0)
        }) {
            return
        }
        let candidates = windowOrder.compactMap { windows[$0] }.filter { candidate in
            let hasTransientFlag = candidate.transientFor != nil || windows.values.contains {
                $0.transientFor == candidate.client
            }
            let isInRequestedGroup = (group.contains(.window) && !candidate.minimized)
                || (group.contains(.icon) && candidate.minimized)
                || (group.contains(.transient) && hasTransientFlag)
            return isVisible(candidate)
                && canReceiveFocus(candidate)
                && isInRequestedGroup
        }
        guard !candidates.isEmpty else { return }
        let current = candidates.firstIndex { $0.client == activeClient }
        let next: Int
        if let current {
            next = (current + (backward ? candidates.count - 1 : 1)) % candidates.count
        } else {
            next = backward ? candidates.count - 1 : 0
        }
        activate(candidates[next], timestamp: timestamp)
    }

    func handleFocusOut(_ event: XFocusChangeEvent) {
        guard resources.enforceKeyFocus,
              focusConfiguration.keyboard == .explicit,
              let activeClient,
              let managed = windows[activeClient],
              event.window == managed.client,
              event.mode == 0,
              event.detail != 2 else { return }
        var focusedWindow: Window = 0
        var revertTo: Int32 = 0
        XGetInputFocus(display, &focusedWindow, &revertTo)
        if desktopWindows.backgrounds.contains(focusedWindow) {
            // A click on the desktop: no window is active, and the focus
            // must stay there for icon keyboard navigation and renaming.
            managed.active = false
            self.activeClient = nil
            XDeleteProperty(display, root, known.netActiveWindow)
            draw(managed)
            invalidateFrontPanel()
            return
        }
        let focusedClient = windows[focusedWindow]?.client ?? clientForFrame[focusedWindow]
        if let focusedClient, let focused = windows[focusedClient], canReceiveFocus(focused) {
            adoptFocus(focused)
            return
        }
        if clientAcceptsInput(managed.client) {
            XSetInputFocus(display, managed.client, 1, 0)
        } else if supportsProtocol(known.wmTakeFocus, client: managed.client) {
            sendProtocol(known.wmTakeFocus, to: managed.client, timestamp: lastUserTime)
        }
    }

    func handleFocusIn(_ event: XFocusChangeEvent) {
        guard event.mode == 0, event.detail != 2,
              let client = windows[event.window]?.client ?? clientForFrame[event.window],
              let managed = windows[client], canReceiveFocus(managed) else { return }
        let permitted = focusTarget(allowing: managed)
        if permitted !== managed {
            activateModal(permitted, timestamp: lastUserTime)
            return
        }
        adoptFocus(managed)
    }

    func adoptFocus(_ managed: ManagedWindow) {
        guard activeClient != managed.client else { return }
        markActive(managed)
        focusPriority &+= 1
        managed.focusPriority = focusPriority
        if focusConfiguration.colormap == .keyboard { installActiveColormap() }
        draw(managed)
        props.writeWindows([managed.client], to: root, property: known.netActiveWindow)
        invalidateFrontPanel()
    }

    func handlePointerEnter(_ event: XCrossingEvent) {
        guard event.mode == 0,
              let client = windows[event.window] != nil ? event.window : clientForFrame[event.window],
              let managed = windows[client] else { return }
        if focusConfiguration.colormap == .pointer {
            pointerColormapClient = managed.client
            installActiveColormap()
        }
        guard focusConfiguration.keyboard == .pointer else { return }
        pendingPointerFocus = (managed.client,
                               Date().addingTimeInterval(Double(focusConfiguration.autoRaiseDelayMilliseconds) / 1_000))
        if focusConfiguration.autoRaiseDelayMilliseconds == 0 {
            pendingPointerFocus = nil
            let autoRaise = focusConfiguration.autoRaise
                || managed.clientResources.clientFocusAutoRaise
            activate(managed, raise: autoRaise)
        } else {
            // X11EventLoop shortens its poll timeout to this deadline and
            // fires the focus transition on the X-owning thread.
        }
    }

    func firePendingPointerFocusIfDue() {
        guard let pending = pendingPointerFocus, Date() >= pending.deadline else { return }
        pendingPointerFocus = nil
        guard !shouldQuit, !isShuttingDown, focusConfiguration.keyboard == .pointer,
              let managed = windows[pending.client], managed.lifecycle.isManaged,
              !managed.minimized, isVisible(managed) else { return }
        let autoRaise = focusConfiguration.autoRaise || managed.clientResources.clientFocusAutoRaise
        activate(managed, raise: autoRaise)
    }

    func handlePointerLeave(_ event: XCrossingEvent) {
        guard event.mode == 0 else { return }
        if focusConfiguration.colormap == .pointer, event.detail != 2,
           pointerColormapClient == (clientForFrame[event.window] ?? event.window) {
            pointerColormapClient = nil
            installActiveColormap()
        }
        pendingPointerFocus = nil
    }

    func loadFocusConfiguration() {
        focusConfiguration.keyboard = resources.keyboardFocusPolicy == .pointer ? .pointer : .explicit
        focusConfiguration.colormap = resources.colormapFocusPolicy == .pointer ? .pointer : .keyboard
        focusConfiguration.autoRaise = resources.focusAutoRaise
        focusConfiguration.autoRaiseDelayMilliseconds = resources.autoRaiseDelay
        focusConfiguration.focusOnMap = resources.startupKeyFocus
    }
}
