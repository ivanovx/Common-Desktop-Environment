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
            let existingWMState = readLongs(from: client, property: wmState, type: wmState, limit: 2).first
            let hasRestartIconicState = existingWMState == 3
            guard attributes.map_state != 0 || hasRestartIconicState else { continue }
            manage(client, attributes: attributes, activateAfterManagement: false)
        }
    }

    func manage(_ client: Window, attributes: XWindowAttributes, activateAfterManagement: Bool) {
        guard windows[client] == nil else { return }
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
        XSelectInput(
            display,
            client,
            XEventMask.structureNotify | XEventMask.propertyChange | XEventMask.colormapChange
            | XEventMask.enterWindow | XEventMask.leaveWindow | XEventMask.focusChange
        )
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
        if readLongs(from: client, property: wmState, type: wmState, limit: 2).first == 3 {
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
        windowOrder.append(client)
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
            showIcon(for: managed)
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
        if supportsProtocol(wmDeleteWindow, client: managed.client) {
            // Let the client perform its normal close handling. If it ignores
            // the request, leave it alone rather than bypassing an unsaved
            // changes prompt or terminating its X connection.
            sendProtocol(wmDeleteWindow, to: managed.client, timestamp: lastUserTime)
            return
        }

        if supportsProtocol(wmSaveYourself, client: managed.client) {
            // Give legacy clients a bounded chance to save before withdrawing
            // the selected window, without terminating their whole X client.
            let timeout = max(1, resources.quitTimeout)
            pendingCloseDeadlines[managed.client] = Date().addingTimeInterval(Double(timeout) / 1_000)
            sendProtocol(wmSaveYourself, to: managed.client, timestamp: lastUserTime)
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
        let types = readLongs(from: window, property: netWmWindowType, type: Atom(4), limit: 32)
        return types.contains(Int(netWmWindowTypeDock)) || types.contains(Int(netWmWindowTypeDesktop))
    }

    func registerDesktopWindow(_ window: Window) {
        guard desktopWindows.insert(window).inserted else { return }
        let types = readLongs(from: window, property: netWmWindowType, type: Atom(4), limit: 32)
        if types.contains(Int(netWmWindowTypeDock)) {
            externalDocks.insert(window)
        } else if types.contains(Int(netWmWindowTypeDesktop)) {
            backgroundWindows.insert(window)
            lowerBackground()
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

    func readTitle(_ client: Window) -> String {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, client, netWmName, 0, 1024, 0, utf8String,
            &type, &format, &count, &remaining, &data
        )
        if status == 0, format == 8, count > 0, let data {
            defer { XFree(data) }
            return String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        }
        if let data { XFree(data) }

        var legacyName: UnsafeMutablePointer<CChar>?
        guard XFetchName(display, client, &legacyName) != 0, let legacyName else { return "" }
        defer { XFree(legacyName) }
        return String(cString: legacyName)
    }

    func loadSizeHints(for managed: ManagedWindow) {
        var hints = XSizeHints()
        var supplied: Int = 0
        guard XGetWMNormalHints(display, managed.client, &hints, &supplied) != 0 else {
            managed.sizeConstraints = ClientSizeConstraints()
            managed.windowGravity = 1
            return
        }

        let flags = Int(hints.flags)
        managed.windowGravity = flags & (1 << 9) != 0 ? Int(hints.win_gravity) : 1
        let minimumWidth = flags & (1 << 4) != 0 ? Int(hints.min_width) : 1
        let minimumHeight = flags & (1 << 4) != 0 ? Int(hints.min_height) : 1
        let hasBaseSize = flags & (1 << 8) != 0
        managed.sizeConstraints = ClientSizeConstraints(
            minimumWidth: minimumWidth,
            minimumHeight: minimumHeight,
            maximumWidth: flags & (1 << 5) != 0 ? Int(hints.max_width) : nil,
            maximumHeight: flags & (1 << 5) != 0 ? Int(hints.max_height) : nil,
            baseWidth: hasBaseSize ? Int(hints.base_width) : (flags & (1 << 4) != 0 ? minimumWidth : 0),
            baseHeight: hasBaseSize ? Int(hints.base_height) : (flags & (1 << 4) != 0 ? minimumHeight : 0),
            widthIncrement: flags & (1 << 6) != 0 ? Int(hints.width_inc) : 1,
            heightIncrement: flags & (1 << 6) != 0 ? Int(hints.height_inc) : 1,
            minimumAspect: flags & (1 << 7) != 0
                ? AspectRatio(Int(hints.min_aspect.x), Int(hints.min_aspect.y))
                : nil,
            maximumAspect: flags & (1 << 7) != 0
                ? AspectRatio(Int(hints.max_aspect.x), Int(hints.max_aspect.y))
                : nil
        )
        if let maximum = managed.clientResources.maximumClientSize {
            managed.sizeConstraints.maximumWidth = managed.sizeConstraints.maximumWidth.map {
                min($0, max(managed.sizeConstraints.minimumWidth, maximum.width))
            } ?? max(managed.sizeConstraints.minimumWidth, maximum.width)
            managed.sizeConstraints.maximumHeight = managed.sizeConstraints.maximumHeight.map {
                min($0, max(managed.sizeConstraints.minimumHeight, maximum.height))
            } ?? max(managed.sizeConstraints.minimumHeight, maximum.height)
        }
    }

    func loadWMHints(for managed: ManagedWindow, applyInitialState: Bool = false) {
        let namedImage = managed.clientResources.clientIconImage
        let previousPixmap = managed.iconPixmap
        let previousMask = managed.iconMask
        managed.iconPixmap = 0
        managed.iconMask = 0
        if let hints = XGetWMHints(display, managed.client) {
            defer { XFree(hints) }
            let flags = Int(hints.pointee.flags)
            if applyInitialState, flags & (1 << 1) != 0 {
                let initialState = Int(hints.pointee.initial_state)
                if initialState == 3 {
                    managed.minimized = true
                } else if initialState == 1 && managed.minimized && windows[managed.client] != nil {
                    activate(managed)
                }
            }

            if managed.clientResources.useClientIcon || namedImage == nil {
                managed.iconPixmap = flags & (1 << 2) != 0 ? hints.pointee.icon_pixmap : 0
                managed.iconMask = flags & (1 << 5) != 0 ? hints.pointee.icon_mask : 0
            }
            // XUrgencyHint (ICCCM 4.1.2.4) maps to EWMH demands-attention.
            let urgent = flags & (1 << 8) != 0
            if urgent != managed.demandsAttention, windows[managed.client] != nil, !managed.active {
                managed.demandsAttention = urgent
                publishWindowState(managed)
                draw(managed)
            }
            if flags & (1 << 4) != 0 {
                managed.iconX = Int(hints.pointee.icon_x)
                managed.iconY = Int(hints.pointee.icon_y)
            }
        }
        if managed.iconPixmap != 0 && !validClientIcon(managed.iconPixmap) {
            report("invalid or unsupported client icon pixmap for window \(managed.client)")
            managed.iconPixmap = 0
            managed.iconMask = 0
        }
        if managed.iconPixmap == 0, let namedImage {
            if let bitmap = iconBitmapCache?.bitmap(named: namedImage) {
                let minimum = resources.iconImageMinimum ?? (16, 16)
                if Int(bitmap.width) >= minimum.width, Int(bitmap.height) >= minimum.height {
                    managed.iconPixmap = bitmap.pixmap
                    managed.iconMask = bitmap.mask
                } else {
                    report("icon image \(namedImage) is smaller than iconImageMinimum")
                }
            } else {
                report("cannot load icon image \(namedImage)")
            }
        }
        guard managed.iconPixmap != previousPixmap || managed.iconMask != previousMask else { return }
        if let icon = managed.icon {
            clientForIcon.removeValue(forKey: icon.window)
            icon.close()
            managed.icon = nil
        }
        if managed.minimized, windows[managed.client] != nil { showIcon(for: managed) }
    }

    func validClientIcon(_ pixmap: Pixmap) -> Bool {
        var sourceRoot: Window = 0
        var x: Int32 = 0
        var y: Int32 = 0
        var width: UInt32 = 0
        var height: UInt32 = 0
        var border: UInt32 = 0
        var sourceDepth: UInt32 = 0
        let minimum = resources.iconImageMinimum ?? (16, 16)
        return XGetGeometry(
            display, pixmap, &sourceRoot, &x, &y, &width, &height, &border, &sourceDepth
        ) != 0 && sourceRoot == root
            && Int(width) >= minimum.width && Int(height) >= minimum.height
            && (sourceDepth == 1 || sourceDepth == UInt32(depth))
    }

    func readMotifPolicy(
        _ client: Window,
        isTransient: Bool,
        resources: MwmResources? = nil
    ) -> MotifWindowPolicy {
        let property = readLongs(from: client, property: motifWmHints, type: motifWmHints, limit: 5)
        let effective = resources ?? self.resources
        let systemModalAllowed = !windows.values.contains {
            $0.client != client && $0.policy.inputMode == .systemModal
        }
        return MotifWindowPolicy(
            property: property,
            isTransient: isTransient,
            systemModalAllowed: systemModalAllowed,
            resourceFunctions: MotifWindowPolicy.resourceFunctions(effective.clientFunctions),
            resourceDecorations: MotifWindowPolicy.resourceDecorations(effective.clientDecoration),
            frameBorderWidth: effective.frameBorderWidth,
            resizeBorderWidth: effective.resizeBorderWidth,
            usesDecorationHints: effective.useClientDecorationHints,
            scale: DisplayScale.factor
        ).applying(windowType: readWindowType(client, isTransient: isTransient))
    }

    func updateMotifPolicy(_ managed: ManagedWindow) {
        let frame = currentFrameRect(managed)
        let oldLayout = managed.layout
        let transient = readTransientFor(managed.client)
        managed.clientResources = readClientResources(managed.client)
        managed.policy = readMotifPolicy(
            managed.client,
            isTransient: transient.isTransient,
            resources: managed.clientResources
        )
        managed.transientFor = managed.policy.inputMode == .systemModal
            ? nil
            : validTransientParent(transient.parent, for: managed.client)
        if managed.fullscreenGeometry != nil { managed.policy = managed.policy.fullscreen }
        let newLayout = managed.layout
        let newFrame = FrameRect(
            x: frame.x + oldLayout.clientX - newLayout.clientX,
            y: frame.y + oldLayout.clientY - newLayout.clientY,
            width: newLayout.frameWidth,
            height: newLayout.frameHeight
        )
        applyGeometry(managed, frame: newFrame)
        installModalGrab()
        publishWindowState(managed)
        publishAllowedActions(managed)
        publishFrameExtents(managed)
        draw(managed)
    }

    func readClientResources(_ client: Window) -> MwmResources {
        var hints = XClassHint()
        var instance = "defaults"
        var className = "defaults"
        if XGetClassHint(display, client, &hints) != 0 {
            if let resName = hints.res_name { instance = String(cString: resName) }
            if let resClass = hints.res_class { className = String(cString: resClass) }
            if let resName = hints.res_name { XFree(resName) }
            if let resClass = hints.res_class { XFree(resClass) }
        }
        var effectiveDatabase = ResourceDatabase(resourceDatabase)
        effectiveDatabase.merge(commandLineResourceDatabase)
        var clientResources = MwmResources()
        clientResources.merge(environment: ProcessInfo.processInfo.environment)
        clientResources.merge(
            effectiveDatabase,
            screen: Int(screen),
            screenName: resources.screenNames[Int(screen)],
            client: (instance, className),
            applicationName: applicationName,
            applicationIdentity: applicationIdentity
        )
        return clientResources
    }

    func readTransientFor(_ client: Window) -> (isTransient: Bool, parent: Window?) {
        var parent: Window = 0
        guard XGetTransientForHint(display, client, &parent) != 0 else { return (false, nil) }
        return (true, parent != 0 && parent != client && parent != root ? parent : nil)
    }

    func validTransientParent(_ parent: Window?, for client: Window) -> Window? {
        var current = parent
        var visited: Set<Window> = [client]
        while let window = current {
            guard visited.insert(window).inserted else {
                report("ignoring cyclic WM_TRANSIENT_FOR relationship for window \(client)")
                return nil
            }
            guard windowAttributes(for: window) != nil else { return nil }
            current = readTransientFor(window).parent
        }
        return parent
    }

    /// Re-evaluate the whole graph when a parent is mapped or a transient hint
    /// changes. This handles children mapped before their parent and rejects
    /// cycles even when one link belonged to a not-yet-managed client.
    func resolveTransientRelationships() {
        var changed = false
        for managed in windowOrder.compactMap({ windows[$0] }) {
            let hint = readTransientFor(managed.client)
            let parent = managed.policy.inputMode == .systemModal
                ? nil
                : validTransientParent(hint.parent, for: managed.client)
            if managed.transientFor != parent {
                managed.transientFor = parent
                changed = true
            }
            if !managed.hasExplicitWorkspace, let parent, let leader = windows[parent],
               managed.workspace != leader.workspace {
                managed.workspace = leader.workspace
                managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
                publishWindowWorkspace(managed)
                updateVisibility(managed)
                changed = true
            }
        }
        guard changed else { return }
        installModalGrab()
        reconcileActiveWindow()
    }

    func transientLeader(of managed: ManagedWindow) -> ManagedWindow {
        var leader = managed
        var visited: Set<Window> = [managed.client]
        while let parent = leader.transientFor,
              visited.insert(parent).inserted,
              let next = windows[parent] {
            leader = next
        }
        return leader
    }

    func transientTree(of managed: ManagedWindow) -> [ManagedWindow] {
        var result: [ManagedWindow] = []
        var pending = [managed.client]
        var visited: Set<Window> = []
        while let client = pending.popLast() {
            guard visited.insert(client).inserted, let member = windows[client] else { continue }
            result.append(member)
            let children = windows.values
                .filter { $0.transientFor == client }
                .sorted { $0.client < $1.client }
                .map(\.client)
            pending.append(contentsOf: children.reversed())
        }
        return result
    }

    func unmanage(_ managed: ManagedWindow, destroyed: Bool) {
        guard managed.lifecycle.isManaged else { return }
        if instantTitleTarget == managed.client { closeInstantTitleDialog() }
        if workspacePresenceTarget == managed.client { closeWorkspacePresence() }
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
        updateColormapSubscriptions(for: managed, new: [])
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
        windowOrder.removeAll { $0 == managed.client }
        clientListOrder.removeAll { $0 == managed.client }
        if let icon = managed.icon {
            clientForIcon.removeValue(forKey: icon.window)
            icon.close()
        }
        removeFromIconBox(managed)
        for command in clientCommandRegistry.commands.values
            where command.notifyWindow == UInt32(managed.client) {
            clientCommandRegistry.remove(command.id)
        }
        clientForFrame.removeValue(forKey: managed.frame)
        if activeClient == managed.client { activeClient = nil }
        managed.decoration.invalidate()
        teardownSync(managed)
        colormapCache.removeValue(forKey: managed.client)
        for window in managed.colormapWindows { colormapCache.removeValue(forKey: window) }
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
        if activeClient == nil { XDeleteProperty(display, root, netActiveWindow) }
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
