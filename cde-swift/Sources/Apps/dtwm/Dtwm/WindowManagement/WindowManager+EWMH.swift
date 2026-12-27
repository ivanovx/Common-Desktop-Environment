import CX11
import DtwmCore
import Foundation
import MotifX11

// Extended Window Manager Hints (freedesktop.org EWMH 1.5) beyond the core
// set in Events/Properties: window types, client-initiated move/resize,
// fullscreen, sticky, initial _NET_WM_STATE, showing-desktop mode, and
// screen geometry changes (RandR).
extension WindowManager {
    // MARK: Supporting window

    /// EWMH requires _NET_SUPPORTING_WM_CHECK to name a child window that
    /// carries the same property and the WM name; toolkits (GTK, Qt, Java)
    /// verify both ends before trusting the WM's EWMH support.
    func createSupportingWindow() {
        guard supportingWindow == 0 else { return }
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        supportingWindow = XCreateWindow(
            display, root, -100, -100, 1, 1, 0, 0, X11WindowClass.inputOnly, nil,
            XWindowAttributeMask.overrideRedirect, &attributes
        )
        guard supportingWindow != 0 else { return }
        let name = "\(applicationIdentity)-swift"
        props.writeWindows([supportingWindow], to: supportingWindow, property: known.netSupportingWmCheck)
        props.writeUtf8(name, to: supportingWindow, property: known.netWmName)
        props.writeCardinal(Int(getpid()), to: supportingWindow, property: atoms["_NET_WM_PID"])
        props.writeWindows([supportingWindow], to: root, property: known.netSupportingWmCheck)
        props.writeUtf8(name, to: root, property: known.netWmName)
    }

    func destroySupportingWindow() {
        guard supportingWindow != 0 else { return }
        XDestroyWindow(display, supportingWindow)
        supportingWindow = 0
    }

    // MARK: Window types

    func readWindowType(_ client: Window, isTransient: Bool) -> EwmhWindowType {
        let names = props.readAtoms(from: client, property: known.netWmWindowType, limit: 16).compactMap { atom in
            EwmhWindowType.allCases.first { atoms[$0.rawValue] == atom }?.rawValue
        }
        return EwmhWindowType.resolve(names, isTransient: isTransient)
    }

    // MARK: Focus of new windows

    /// Whether a new window may take the focus. One whose program started
    /// before the user last typed in the active window (a slow browser, a
    /// message that pops up) waits its turn and asks for attention.
    func mayTakeFocus(_ managed: ManagedWindow) -> Bool {
        guard let active = activeClient, active != managed.client, let current = windows[active], !current.minimized,
              managed.transientFor != active else { return true }
        guard let started = userTime(of: managed.client) else { return true }
        if started == 0 { return false }
        guard let used = userTime(of: active), used != 0 else { return true }
        // Server time wraps every 49 days.
        return Int32(bitPattern: started &- used) >= 0
    }

    private func userTime(of client: Window) -> UInt32? {
        let own = props.readCardinal(from: client, property: atoms["_NET_WM_USER_TIME"])
        let holder = props.readLongs(from: client, property: atoms["_NET_WM_USER_TIME_WINDOW"],
                                     type: XPredefinedAtom.window, limit: 1).first
        let held = holder.flatMap { props.readCardinal(from: Window(bitPattern: $0), property: atoms["_NET_WM_USER_TIME"]) }
        return (held ?? own).map { UInt32(truncatingIfNeeded: $0) }
    }

    // MARK: Desktop geometry

    func publishDesktopGeometry() {
        let width = Int(XDisplayWidth(display, screen))
        let height = Int(XDisplayHeight(display, screen))
        props.writeCardinals([width, height], to: root, property: atoms["_NET_DESKTOP_GEOMETRY"])
        props.writeCardinals(Array(repeating: 0, count: workspaces.count * 2), to: root,
                             property: atoms["_NET_DESKTOP_VIEWPORT"])
        props.writeCardinal(showingDesktop ? 1 : 0, to: root, property: atoms["_NET_SHOWING_DESKTOP"])
        // The switcher in the panel: two rows, from the top left.
        props.writeCardinals([0, (workspaces.count + 1) / 2, workspaces.count > 1 ? 2 : 1, 0], to: root,
                             property: atoms["_NET_DESKTOP_LAYOUT"])
    }

    /// Root ConfigureNotify: the screen changed size (xrandr, WSLg window,
    /// VNC client resize). Xlib caches the screen size in its Screen record
    /// and only libXrandr's XRRUpdateConfiguration refreshes it; doing the
    /// same update here keeps every XDisplayWidth/Height caller correct
    /// without linking Xrandr.
    func handleRootConfigure(_ event: XConfigureEvent) {
        guard event.window == root, let screenRecord = XScreenOfDisplay(display, screen) else { return }
        let width = Int32(event.width)
        let height = Int32(event.height)
        guard screenRecord.pointee.width != width || screenRecord.pointee.height != height else { return }
        screenRecord.pointee.width = width
        screenRecord.pointee.height = height
        report("screen resized to \(width)x\(height)")
        frontPanel?.relayout()
        if let panel = frontPanel {
            let strut = [0, 0, 0, panel.height]
            let partial = [0, 0, 0, panel.height, 0, 0, 0, 0, 0, 0, 0, Int(width) - 1]
            props.writeCardinals(strut, to: panel.window, property: known.netWmStrut)
            props.writeCardinals(partial, to: panel.window, property: known.netWmStrutPartial)
        }
        publishDesktopGeometry()
        updateWorkarea()
        notifications?.moved(to: notificationArea)
        let screenRect = FrameRect(x: 0, y: 0, width: Int(width), height: Int(height))
        for managed in windows.values {
            if managed.fullscreenGeometry != nil {
                managed.clientWidth = screenRect.width
                managed.clientHeight = screenRect.height
                applyGeometry(managed, frame: screenRect)
            } else if managed.restoreGeometry == nil {
                // Bring windows that are now off-screen back into view.
                let current = currentFrameRect(managed)
                let visible = forceOnScreen(current)
                if visible != current { applyGeometry(managed, frame: visible) }
            }
            draw(managed)
        }
        invalidateFrontPanel()
    }

    // MARK: Client-initiated move/resize

    enum MoveResizeDirection {
        static let sizeKeyboard = 9
        static let moveKeyboard = 10
        static let move = 8
        static let cancel = 11
    }

    /// _NET_WM_MOVERESIZE: a client without a WM title bar (GTK headerbar,
    /// browsers, Electron) asks the WM to drag it. data: x_root, y_root,
    /// direction, button, source.
    func handleWmMoveResize(_ event: XClientMessageEvent, managed: ManagedWindow) {
        let direction = event.data.l.2
        if direction == MoveResizeDirection.cancel {
            guard let drag, drag.client == managed.client else { return }
            flushPendingResize()
            self.drag = nil
            feedback.hide()
            XUngrabPointer(display, 0)
            return
        }
        if direction == MoveResizeDirection.sizeKeyboard || direction == MoveResizeDirection.moveKeyboard {
            beginInteractiveConfiguration(managed, resize: direction == MoveResizeDirection.sizeKeyboard)
            return
        }
        guard drag == nil, (0...8).contains(direction) else { return }
        let mode: DragOperation.Mode
        if direction == MoveResizeDirection.move {
            guard managed.policy.canMove else { return }
            mode = .move
        } else {
            guard managed.policy.canResize else { return }
            // 0 = top-left, clockwise to 7 = left.
            let edges: [ResizeEdges] = [
                ResizeEdges(left: true, right: false, top: true, bottom: false),
                ResizeEdges(left: false, right: false, top: true, bottom: false),
                ResizeEdges(left: false, right: true, top: true, bottom: false),
                ResizeEdges(left: false, right: true, top: false, bottom: false),
                ResizeEdges(left: false, right: true, top: false, bottom: true),
                ResizeEdges(left: false, right: false, top: false, bottom: true),
                ResizeEdges(left: true, right: false, top: false, bottom: true),
                ResizeEdges(left: true, right: false, top: false, bottom: false),
            ]
            mode = .resize(edges[direction])
        }
        // The button may already be up when the message arrives; starting a
        // grab then would leave the window glued to the pointer.
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        let anyButton: UInt32 = 0x1F00
        guard XQueryPointer(display, root, &rootWindow, &child, &rootX, &rootY, &childX, &childY, &mask) != 0,
              mask & anyButton != 0 else { return }
        guard XGrabPointer(
            display, root, 0, UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
            1, 1, 0, 0, lastUserTime
        ) == 0 else { return }
        if managed.restoreGeometry != nil, case .move = mode {
            // Dragging a maximized window restores its size first.
            restoreGeometry(managed)
        }
        let geometry = currentFrameRect(managed)
        drag = DragOperation(
            client: managed.client, mode: mode,
            startRootX: Int(rootX), startRootY: Int(rootY),
            origin: geometry, initial: geometry, latest: geometry
        )
        showFeedback(for: managed, geometry: geometry, option: feedbackOption(for: mode))
    }

    /// _NET_MOVERESIZE_WINDOW: a pager/taskbar moves or resizes a client.
    /// data.l[0] = gravity (bits 0-7) | x,y,width,height present (bits 8-11)
    /// | source (bits 12-15); data.l[1...4] = client x, y, width, height.
    func handleMoveResizeWindow(_ event: XClientMessageEvent, managed: ManagedWindow) {
        let flags = event.data.l.0
        var gravity = flags & 0xFF
        if gravity == 0 { gravity = managed.windowGravity }
        let metrics = managed.policy.metrics
        let current = currentFrameRect(managed)
        var width = managed.clientWidth
        var height = managed.clientHeight
        if flags & (1 << 10) != 0 { width = max(1, event.data.l.3) }
        if flags & (1 << 11) != 0 { height = max(1, event.data.l.4) }
        let constrained = managed.sizeConstraints.constrain(width: width, height: height)
        let frameWidth = constrained.width + metrics.border * 2
        let frameHeight = constrained.height + metrics.titleHeight + metrics.border * 2
        var rect = gravityAnchoredFrame(current, width: frameWidth, height: frameHeight, gravity: gravity)
        let offset = gravityOffset(
            gravity,
            layout: FrameLayout(clientWidth: constrained.width, clientHeight: constrained.height, metrics: metrics),
            borderWidth: 0
        )
        if flags & (1 << 8) != 0 { rect.x = event.data.l.1 - offset.x }
        if flags & (1 << 9) != 0 { rect.y = event.data.l.2 - offset.y }
        managed.clientWidth = constrained.width
        managed.clientHeight = constrained.height
        if !applyGeometry(managed, frame: rect) { sendConfigureNotify(managed, frame: currentFrameRect(managed)) }
        draw(managed)
    }

    // MARK: States

    /// The whole screen; a client-decorated window keeps its shadow outside.
    func resizeFullscreen(_ managed: ManagedWindow) {
        let shadow = clientShadowExtents(managed)
        let screenRect = shadow.around(FrameRect(x: 0, y: 0, width: Int(XDisplayWidth(display, screen)),
                                                 height: Int(XDisplayHeight(display, screen))))
        managed.clientWidth = screenRect.width
        managed.clientHeight = screenRect.height
        applyGeometry(managed, frame: screenRect, allowOffscreen: !shadow.isZero)
    }

    /// Fullscreen drops the frame and covers the whole screen, above the
    /// panel; leaving it restores the frame and the previous geometry.
    func setFullscreen(_ managed: ManagedWindow, _ enabled: Bool) {
        if enabled {
            guard managed.fullscreenGeometry == nil else { return }
            managed.fullscreenGeometry = currentFrameRect(managed)
            managed.policy = managed.policy.fullscreen
            resizeFullscreen(managed)
            XRaiseWindow(display, managed.frame)
        } else {
            guard let geometry = managed.fullscreenGeometry else { return }
            managed.fullscreenGeometry = nil
            managed.policy = readMotifPolicy(
                managed.client, isTransient: readTransientFor(managed.client).isTransient,
                resources: managed.clientResources
            )
            let metrics = managed.policy.metrics
            managed.clientWidth = max(1, geometry.width - metrics.border * 2)
            managed.clientHeight = max(1, geometry.height - metrics.titleHeight - metrics.border * 2)
            applyGeometry(managed, frame: geometry)
            raiseDocks()
        }
        publishFrameExtents(managed)
        publishAllowedActions(managed)
        draw(managed)
    }

    /// Sticky = present on every workspace.
    func setSticky(_ managed: ManagedWindow, _ enabled: Bool) {
        guard enabled != (managed.workspace == nil) else { return }
        managed.workspace = enabled ? nil : workspaces.current
        managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
        publishWindowWorkspace(managed)
        updateVisibility(managed)
    }

    /// Honour _NET_WM_STATE set by the client before it was mapped (e.g. a
    /// video player or browser restarting in fullscreen).
    func applyInitialNetWmState(_ managed: ManagedWindow) {
        let requested = Set(props.readAtoms(from: managed.client, property: known.netWmState, limit: 32))
        guard !requested.isEmpty else { return }
        if requested.contains(atoms["_NET_WM_STATE_SKIP_TASKBAR"]) { managed.skipTaskbar = true }
        if requested.contains(atoms["_NET_WM_STATE_SKIP_PAGER"]) { managed.skipPager = true }
        if requested.contains(known.netWmStateAbove) { managed.alwaysOnTop = true }
        if requested.contains(known.netWmStateBelow) { managed.alwaysBelow = true }
        if requested.contains(known.netWmStateDemandsAttention) { managed.demandsAttention = true }
        if requested.contains(known.netWmStateModal) { managed.modal = true }
        if requested.contains(atoms["_NET_WM_STATE_STICKY"]) { setSticky(managed, true) }
        if requested.contains(known.netWmStateFullscreen) {
            setFullscreen(managed, true)
        } else if requested.contains(known.netWmStateMaximizedVert) && requested.contains(known.netWmStateMaximizedHorz) {
            maximize(managed)
        }
    }

    // MARK: Showing desktop

    /// _NET_SHOWING_DESKTOP: hide every window to reveal the desktop, then
    /// bring back exactly the ones that were hidden.
    func setShowingDesktop(_ enabled: Bool) {
        guard enabled != showingDesktop else { return }
        showingDesktop = enabled
        if enabled {
            hiddenForDesktop = clientListOrder.filter { client in
                guard let managed = windows[client] else { return false }
                return !managed.minimized && isVisible(managed)
            }
            for client in hiddenForDesktop { if let managed = windows[client] { minimize(managed) } }
        } else {
            for client in hiddenForDesktop { if let managed = windows[client] { restore(managed) } }
            hiddenForDesktop = []
        }
        props.writeCardinal(enabled ? 1 : 0, to: root, property: atoms["_NET_SHOWING_DESKTOP"])
    }
}
