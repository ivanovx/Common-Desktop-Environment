import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Client adoption, framing, ICCCM hint loading, close requests and unmanagement.
extension WindowManager {
    func adoptExistingWindows() {
        var rootReturn: Window = 0
        var parentReturn: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        guard XQueryTree(display, root, &rootReturn, &parentReturn, &children, &count) != 0 else { return }
        defer { if let children { XFree(children) } }
        guard let children else { return }
        var clientIconWindows: Set<Window> = []
        for index in 0..<Int(count) {
            let candidate = children[index]
            guard let hints = XGetWMHints(display, candidate) else { continue }
            defer { XFree(hints) }
            if Int(hints.pointee.flags) & (1 << 3) != 0, hints.pointee.icon_window != 0 {
                clientIconWindows.insert(hints.pointee.icon_window)
            }
        }
        for index in 0..<Int(count) {
            let client = children[index]
            guard !clientIconWindows.contains(client) else { continue }
            guard let attributes = windowAttributes(for: client),
                  attributes.override_redirect == 0 else { continue }
            if isDesktopWindow(client) {
                registerDesktopWindow(client)
                continue
            }
            let existingWMState = props.readLongs(from: client, property: known.wmState, type: known.wmState, limit: 2).first
            let hasRestartIconicState = existingWMState == 3
            guard attributes.map_state != 0 || hasRestartIconicState else { continue }
            manage(client, attributes: attributes, activateAfterManagement: false)
        }
    }

    func manage(_ client: Window, attributes: XWindowAttributes, activateAfterManagement: Bool) {
        guard windows[client] == nil else { return }
        XSelectInput(
            display,
            client,
            XEventMask.structureNotify | XEventMask.propertyChange | XEventMask.colormapChange
            | XEventMask.enterWindow | XEventMask.leaveWindow | XEventMask.focusChange
        )
        props.listing(client) {
            frame(client, attributes: attributes, activateAfterManagement: activateAfterManagement)
        }
    }

    private func frame(_ client: Window, attributes: XWindowAttributes, activateAfterManagement: Bool) {
        let clientWidth = max(Int(attributes.width), 1)
        let clientHeight = max(Int(attributes.height), 1)
        let transient = readTransientFor(client)
        let clientResources = readClientResources(client)
        let policy = readMotifPolicy(
            client,
            isTransient: transient.isTransient,
            resources: clientResources
        )
        let metrics = policy.metrics
        let layout = FrameLayout(clientWidth: clientWidth, clientHeight: clientHeight, metrics: metrics)
        let framePosition = initialFramePosition(
            client: client,
            attributes: attributes,
            layout: layout
        )
        // Create the frame with the body color as its background: the old
        // black (pixel 0) background flashed whenever the frame was mapped
        // or grew before the decoration and the client had repainted.
        let body = renderer.bodyColor(for: clientResources)
        let frame = XCreateSimpleWindow(
            display,
            root,
            framePosition.x,
            framePosition.y,
            UInt32(layout.frameWidth),
            UInt32(layout.frameHeight),
            0,
            0,
            blitter.pixel(red: body.red, green: body.green, blue: body.blue,
                          colormap: XDefaultColormap(display, screen))
        )
        guard frame != 0 else { return }
        placeBelowDocks(frame)
        // Keep frame pixels on resize: only newly exposed area is cleared
        // and repainted, instead of the whole frame flashing per step.
        var frameAttributes = XSetWindowAttributes()
        frameAttributes.bit_gravity = 1 // NorthWestGravity
        XChangeWindowAttributes(display, frame, XWindowAttributeMask.bitGravity, &frameAttributes)

        XSelectInput(
            display,
            frame,
            XEventMask.exposure | XEventMask.buttonPress | XEventMask.buttonRelease
                | XEventMask.pointerMotion | XEventMask.substructureNotify | XEventMask.substructureRedirect
        )
        guard let gc = XCreateGC(display, frame, 0, nil) else {
            XDestroyWindow(display, frame)
            return
        }
        installClientButtonGrabs(client)
        XAddToSaveSet(display, client)
        XSetWindowBorderWidth(display, client, 0)
        XReparentWindow(display, client, frame, Int32(layout.clientX), Int32(layout.clientY))
        let managed = ManagedWindow(
            client: client,
            frame: frame,
            gc: gc,
            title: readTitle(client),
            width: clientWidth,
            height: clientHeight,
            policy: policy,
            originalBorderWidth: Int(attributes.border_width)
        )
        managed.clientResources = clientResources
        managed.transientHint = transient
        managed.windowType = readWindowType(client, isTransient: transient.isTransient)
        if managed.windowType.staysOnTop { managed.alwaysOnTop = true }
        let requestedWorkspace = readWorkspace(client)
        managed.workspace = requestedWorkspace.found ? requestedWorkspace.index : workspaces.current
        managed.hasExplicitWorkspace = requestedWorkspace.found
        managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
        managed.transientFor = policy.inputMode == .systemModal
            ? nil
            : validTransientParent(transient.parent, for: client)
        if !requestedWorkspace.found, let parent = managed.transientFor, let leader = windows[parent] {
            managed.workspace = leader.workspace
        }
        loadSizeHints(for: managed)
        loadColormapWindows(for: managed)
        loadWMHints(for: managed, applyInitialState: true)
        if props.readLongs(from: client, property: known.wmState, type: known.wmState, limit: 2).first == 3 {
            managed.minimized = true
        }
        restoreSessionState(for: managed)
        loadWorkspaceHints(for: managed)
        if managed.lifecycle.state == .withdrawn {
            _ = managed.lifecycle.manage(initialState: .normal)
        }
        let constrained = managed.sizeConstraints.constrain(width: clientWidth, height: clientHeight)
        managed.clientWidth = constrained.width
        managed.clientHeight = constrained.height
        windows[client] = managed
        stackOrder.append(client)
        clientListOrder.append(client)
        clientForFrame[frame] = client
        setupShape(managed)
        loadTitleIcon(managed)
        setupSync(managed)
        resolveTransientRelationships()
        installModalGrab()
        applyGeometry(managed, frame: FrameRect(x: Int(framePosition.x), y: Int(framePosition.y),
                                                width: layout.frameWidth, height: layout.frameHeight))
        applyInitialNetWmState(managed)
        publishWindowWorkspace(managed)
        draw(managed)
        if managed.minimized {
            setWMState(client, state: 3)
            publishWindowState(managed)
        } else {
            XMapWindow(display, client)
            if isVisible(managed) { XMapWindow(display, frame) }
            setWMState(client, state: 1)
        }
        sendClientOffsetMessage(managed)
        publishWindowState(managed)
        publishAllowedActions(managed)
        publishFrameExtents(managed)
        publishClientList()
        if activateAfterManagement
            && managed.windowType.takesFocusOnMap
            && !managed.minimized
            && resources.startupKeyFocus
            && resources.autoKeyFocus {
            if mayTakeFocus(managed) {
                activate(managed)
            } else {
                managed.demandsAttention = true
                publishWindowState(managed)
            }
        }
        let arrangedInGrid = !managed.minimized && tileFourWindowsIfReady()
        if !arrangedInGrid, framePosition.interactive, !managed.restoredFromSession,
           !managed.minimized, isVisible(managed) {
            beginInteractivePlacement(managed)
        }
    }

    func windowAttributes(for window: Window) -> XWindowAttributes? {
        if cachedAttributesWindow == window {
            return cachedWindowAttributes
        }
        var attributes = XWindowAttributes()
        guard XGetWindowAttributes(display, window, &attributes) != 0 else {
            cachedAttributesWindow = 0
            return nil
        }
        cachedWindowAttributes = attributes
        cachedAttributesWindow = window
        return attributes
    }

    func requestClose(_ managed: ManagedWindow) {
        guard managed.policy.canClose else { return }
        if supportsProtocol(known.wmDeleteWindow, client: managed.client) {
            // Let the client perform its normal close handling. If it ignores
            // the request, leave it alone rather than bypassing an unsaved
            // changes prompt or terminating its X connection.
            sendProtocol(known.wmDeleteWindow, to: managed.client, timestamp: lastUserTime)
            return
        }

        if supportsProtocol(known.wmSaveYourself, client: managed.client) {
            // Give legacy clients a bounded chance to save before withdrawing
            // the selected window, without terminating their whole X client.
            let timeout = max(1, resources.quitTimeout)
            pendingCloseDeadlines[managed.client] = Date().addingTimeInterval(Double(timeout) / 1_000)
            sendProtocol(known.wmSaveYourself, to: managed.client, timestamp: lastUserTime)
            return
        }

        // X11 has no portable per-window kill operation. For clients without
        // either close protocol, withdraw the selected window rather than
        // XKillClient, which can close every window on that connection.
        withdrawForClose(managed)
    }

    func expireSaveYourselfCloses() {
        let now = Date()
        let expired = pendingCloseDeadlines.compactMap { client, deadline in
            deadline <= now ? client : nil
        }
        for client in expired {
            pendingCloseDeadlines.removeValue(forKey: client)
            if let managed = windows[client] { withdrawForClose(managed) }
        }
    }

    func withdrawForClose(_ managed: ManagedWindow) {
        guard windows[managed.client] != nil else { return }
        XUnmapWindow(display, managed.client)
        XFlush(display)
    }

    func isDesktopWindow(_ window: Window) -> Bool {
        let types = props.readLongs(from: window, property: known.netWmWindowType, type: Atom(4), limit: 32)
        return types.contains(Int(known.netWmWindowTypeDock)) || types.contains(Int(known.netWmWindowTypeDesktop))
    }

    func registerDesktopWindow(_ window: Window) {
        guard !desktopWindows.contains(window) else { return }
        let types = props.readLongs(from: window, property: known.netWmWindowType, type: Atom(4), limit: 32)
        if types.contains(Int(known.netWmWindowTypeDock)) {
            desktopWindows.insert(window, as: .dock)
        } else if types.contains(Int(known.netWmWindowTypeDesktop)) {
            desktopWindows.insert(window, as: .background)
            lowerBackground()
        } else {
            desktopWindows.insert(window, as: .other)
        }
        // Add to our selection, never replace it: the built-in front panel
        // is registered too, and replacing its mask dropped its ButtonPress
        // and Expose selection (the panel stopped reacting to clicks).
        var attributes = XWindowAttributes()
        let existing = XGetWindowAttributes(display, window, &attributes) != 0 ? attributes.your_event_mask : 0
        XSelectInput(display, window, existing | XEventMask.structureNotify | XEventMask.propertyChange)
        publishClientList()
        updateWorkarea()
    }

    func unmanage(_ managed: ManagedWindow, destroyed: Bool) {
        guard managed.lifecycle.isManaged else { return }
        if instantTitle?.client == managed.client { closeInstantTitleDialog() }
        if workspacePresence?.client == managed.client { closeWorkspacePresence() }
        if drag?.client == managed.client {
            let wasInteractivePlacement = drag?.interactivePlacement == true
            drag = nil
            feedback.hide()
            XUngrabPointer(display, 0)
            if wasInteractivePlacement { XUngrabKeyboard(display, 0) }
        }
        let children = windows.values
            .filter { $0.transientFor == managed.client }
            .sorted { $0.client < $1.client }
        colormaps.observe([], for: managed, isManaged: { windows[$0] != nil })
        let wasActive = activeClient == managed.client
        let hadPointerColormap = pointerColormapClient == managed.client
        if hadPointerColormap { pointerColormapClient = nil }
        windows.removeValue(forKey: managed.client)
        // A transient hint describes a relationship; it does not transfer
        // ownership of the child X window to its parent. Keep surviving child
        // clients managed and orphan them if the parent withdraws or dies.
        for child in children { child.transientFor = nil }
        pendingCloseDeadlines.removeValue(forKey: managed.client)
        let anyModifier = UInt32(1 << 15)
        for window in [managed.frame, managed.client] where modalGrabWindows.remove(window) != nil {
            if destroyed && window == managed.client { continue }
            XUngrabButton(display, 0, anyModifier, window)
        }
        stackOrder.removeAll { $0 == managed.client }
        clientListOrder.removeAll { $0 == managed.client }
        for command in clientCommandRegistry.commands.values
            where command.notifyWindow == UInt32(managed.client) {
            clientCommandRegistry.remove(command.id)
        }
        clientForFrame.removeValue(forKey: managed.frame)
        if activeClient == managed.client { activeClient = nil }
        managed.decoration.invalidate()
        teardownSync(managed)
        colormaps.forget([managed.client] + managed.colormapWindows)
        XFreeGC(display, managed.gc)
        if !destroyed {
            setWMState(managed.client, state: 0)
            XRemoveFromSaveSet(display, managed.client)
            let rect = currentFrameRect(managed)
            let layout = managed.layout
            let offset = gravityOffset(
                managed.windowGravity, layout: layout, borderWidth: managed.originalBorderWidth
            )
            let x = rect.x + layout.clientX - (resources.positionIsFrame ? offset.x : 0)
            let y = rect.y + layout.clientY - (resources.positionIsFrame ? offset.y : 0)
            XSetWindowBorderWidth(display, managed.client, UInt32(managed.originalBorderWidth))
            XReparentWindow(
                display,
                managed.client,
                root,
                Int32(x),
                Int32(y)
            )
        }
        XDestroyWindow(display, managed.frame)
        if managed.active { managed.active = false }
        installModalGrab()
        if activeClient == nil { XDeleteProperty(display, root, known.netActiveWindow) }
        publishClientList()
        // Return focus to the most recently focused window, not to whichever
        // window the dictionary happens to yield first.
        if wasActive, let next = bestPreviousFocus(excluding: [managed.client]) {
            activate(next)
        } else if wasActive {
            installActiveColormap()
        }
        if hadPointerColormap, focusConfiguration.colormap == .pointer {
            installActiveColormap()
        }
        if !isShuttingDown { sessionSavePending = true }
        if destroyed { _ = managed.lifecycle.destroy() }
        else { _ = managed.lifecycle.withdraw() }
    }
}
