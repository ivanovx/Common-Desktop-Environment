import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// X event dispatch and protocol request handlers.
extension WindowManager {
    func process(_ event: inout XEvent) {
        // Widgets (menus, dialogs) repair their own Expose from retained
        // pixels; input still goes through the WM handlers below.
        if event.type == XEventKind.expose, router.route(&event) { return }
        // Clients and frames live in physical pixels, the panel, the menus and
        // the dialogs in logical ones.
        var logical = event
        DisplayScale.toLogical(&logical)
        // The open Launch menu holds the pointer and keyboard grab.
        if launchMenu != nil, handleLaunchMenuEvent(&logical) { return }
        if appletMenu != nil, handleAppletMenuEvent(&logical) { return }
        if systemTray?.handle(&event) == true { return }
        // Extension events (SHAPE, SYNC) have codes past the core range.
        if event.type >= 64, processExtensionEvent(&event) { return }
        // WmMain.c invalidates WmGetWindowAttributes' cache once per event.
        cachedAttributesWindow = 0
        if event.type == XEventKind.buttonPress || event.type == XEventKind.buttonRelease {
            let button = event.xbutton
            replayedButtonEvent = lastButtonEvent.map { sameButtonEvent($0, button) } ?? false
            if !replayedButtonEvent { lastButtonEvent = button }
        }
        switch event.type {
        case XEventKind.keyPress:
            if !handleInstantTitleKeyPress(event.xkey) { handleKeyPress(event.xkey) }
        case XEventKind.mapRequest:
            handleMapRequest(event.xmaprequest)
        case XEventKind.configureRequest:
            handleConfigureRequest(event.xconfigurerequest)
        case XEventKind.expose:
            if event.xexpose.count != 0 { break }
            if frontPanel?.render(event.xexpose.window) == true {
                break
            } else if let box = iconBoxes.values.first(where: { $0.window == event.xexpose.window }) {
                box.render()
            } else if let client = clientForIcon[event.xexpose.window], let managed = windows[client] {
                managed.icon?.render(active: managed.active)
            } else {
                handleExpose(event.xexpose)
            }
        case XEventKind.buttonPress:
            if notifications?.handleButton(logical.xbutton) != true,
               !handleFrontPanelButtonPress(logical.xbutton),
               !handleVersionButtonPress(logical.xbutton),
               !handleInstantTitleButtonPress(logical.xbutton),
               !handleWorkspacePresenceButtonPress(logical.xbutton),
               !handlePopupButtonPress(logical.xbutton) {
                if let box = iconBoxes.values.first(where: { $0.window == event.xbutton.window }) {
                    if !box.handleScroll(
                        button: event.xbutton.button, x: Int(event.xbutton.x), y: Int(event.xbutton.y)
                    ), let client = box.client(at: Int(event.xbutton.y), x: Int(event.xbutton.x)),
                       let managed = windows[client] {
                        if let binding = configuredButtonBinding(for: event.xbutton, context: .icon) {
                            execute(binding.action, for: managed, timestamp: event.xbutton.time)
                        } else if !beginConfiguredButtonAction(
                            event.xbutton, context: .icon, managed: managed
                        ) {
                            activate(managed, timestamp: event.xbutton.time)
                        }
                    }
                } else if let client = clientForIcon[event.xbutton.window], let managed = windows[client] {
                    if let binding = configuredButtonBinding(for: event.xbutton, context: .icon) {
                        execute(binding.action, for: managed, timestamp: event.xbutton.time)
                    } else if !beginConfiguredButtonAction(
                        event.xbutton, context: .icon, managed: managed
                    ) {
                        activate(managed, timestamp: event.xbutton.time)
                    }
                } else {
                    handleButtonPress(event.xbutton)
                }
            }
        case XEventKind.buttonRelease:
            handleButtonRelease(event.xbutton)
        case XEventKind.motionNotify:
            if let popupMenu, event.xmotion.window == popupMenu.window {
                popupMenu.highlight(popupMenu.itemIndex(at: Int(logical.xmotion.y)))
            } else {
                handleMotion(event.xmotion)
            }
        case XEventKind.enterNotify:
            handlePointerEnter(event.xcrossing)
        case XEventKind.leaveNotify:
            handlePointerLeave(event.xcrossing)
        case XEventKind.focusIn:
            handleFocusIn(event.xfocus)
        case XEventKind.focusOut:
            handleFocusOut(event.xfocus)
        case XEventKind.propertyNotify:
            handleProperty(event.xproperty)
        case XEventKind.destroyNotify:
            wsmTransport.requestorDestroyed(event.xdestroywindow.window)
            if let managed = windows[event.xdestroywindow.window] {
                unmanage(managed, destroyed: true)
            } else if desktopWindows.remove(event.xdestroywindow.window) != nil {
                externalDocks.remove(event.xdestroywindow.window)
                backgroundWindows.remove(event.xdestroywindow.window)
                if wsmBackgroundWindow == event.xdestroywindow.window { wsmBackgroundWindow = 0 }
                publishClientList()
                updateWorkarea()
            }
        case XEventKind.unmapNotify:
            handleUnmap(event.xunmap)
        case XEventKind.mapNotify:
            if event.xmap.event == root, isDesktopWindow(event.xmap.window) {
                registerDesktopWindow(event.xmap.window)
            }
        case XEventKind.configureNotify:
            if event.xconfigure.window == root { handleRootConfigure(event.xconfigure) }
        case XEventKind.reparentNotify:
            handleReparent(event.xreparent)
        case XEventKind.clientMessage:
            if frontPanel?.handleClientMessage(event.xclient) != true {
                handleClientMessage(event.xclient)
            }
        case XEventKind.selectionClear:
            selectionOwners.remove(event.xselectionclear.selection)
            wsmTransport.selectionLost(event.xselectionclear.selection)
        case XEventKind.selectionRequest:
            handleSelectionRequest(event.xselectionrequest)
        case XEventKind.selectionNotify:
            if wsmTransport.handle(event.xselection) {
                break
            } else if let command = frontPanel?.handleSelectionNotify(event.xselection) {
                launch(command)
            }
        case XEventKind.colormapNotify:
            handleColormapNotify(event.xcolormap)
        default:
            break
        }
    }

    func handleMapRequest(_ request: XMapRequestEvent) {
        if let managed = windows[request.window] {
            if managed.minimized && !resources.deiconifyKeyFocus {
                _ = deiconify(managed)
            } else {
                activate(managed)
            }
            return
        }
        guard let attributes = windowAttributes(for: request.window) else { return }
        if isDesktopWindow(request.window) {
            registerDesktopWindow(request.window)
            XMapWindow(display, request.window)
            return
        }
        if attributes.override_redirect != 0 {
            XMapWindow(display, request.window)
        } else {
            manage(request.window, attributes: attributes, activateAfterManagement: true)
        }
    }

    func handleConfigureRequest(_ request: XConfigureRequestEvent) {
        guard let managed = windows[request.window] else {
            var changes = XWindowChanges()
            changes.x = request.x
            changes.y = request.y
            changes.width = request.width
            changes.height = request.height
            changes.border_width = request.border_width
            changes.sibling = request.above
            changes.stack_mode = request.detail
            XConfigureWindow(display, request.window, UInt32(request.value_mask), &changes)
            return
        }

        let mask = Int(request.value_mask)
        let geometryMask = XConfigureMask.x | XConfigureMask.y
            | XConfigureMask.width | XConfigureMask.height
        if mask & geometryMask != 0 {
            let old = currentFrameRect(managed)
            let savedGeometry = managed.fullscreenGeometry ?? managed.restoreGeometry
            let metrics = managed.policy.metrics
            let base = savedGeometry ?? old
            var x = base.x
            var y = base.y
            var width = max(1, base.width - metrics.border * 2)
            var height = max(1, base.height - metrics.titleHeight - metrics.border * 2)
            if mask & XConfigureMask.x != 0 {
                x = resources.positionIsFrame
                    ? Int(request.x)
                    : Int(request.x) - managed.layout.clientX
            }
            if mask & XConfigureMask.y != 0 {
                y = resources.positionIsFrame
                    ? Int(request.y)
                    : Int(request.y) - managed.layout.clientY
            }
            if mask & XConfigureMask.width != 0 { width = Int(request.width) }
            if mask & XConfigureMask.height != 0 { height = Int(request.height) }
            let constrained = managed.sizeConstraints.constrain(width: width, height: height)
            let requested = FrameRect(
                x: x,
                y: y,
                width: constrained.width + metrics.border * 2,
                height: constrained.height + metrics.titleHeight + metrics.border * 2
            )
            var changed = false
            if managed.fullscreenGeometry != nil {
                managed.fullscreenGeometry = requested
            } else if managed.restoreGeometry != nil {
                managed.restoreGeometry = requested
            } else {
                managed.clientWidth = constrained.width
                managed.clientHeight = constrained.height
                let visibleRequest = resources.positionOnScreen ? forceOnScreen(requested) : requested
                changed = applyGeometry(managed, frame: visibleRequest)
                if changed { draw(managed) }
            }
            // ICCCM 4.1.5: a denied or no-op request still gets a synthetic
            // ConfigureNotify with the real geometry, or toolkits that wait
            // for it (Java AWT, Motif, some GTK paths) stall.
            if !changed { sendConfigureNotify(managed, frame: currentFrameRect(managed)) }
        }
        if mask & XConfigureMask.stackMode != 0 {
            // ConfigureRequest sibling IDs refer to client windows. The X
            // hierarchy contains manager-owned frames instead, so translate
            // the sibling before applying the requested stack mode.
            var changes = XWindowChanges()
            var configureMask = UInt32(1 << 6) // CWStackMode
            changes.stack_mode = request.detail
            if mask & XConfigureMask.sibling != 0 {
                let sibling = windows[request.above]?.frame
                    ?? clientForFrame[request.above].flatMap { windows[$0]?.frame }
                    ?? (desktopWindows.contains(request.above) ? request.above : nil)
                if let sibling, sibling != managed.frame {
                    changes.sibling = sibling
                    configureMask |= UInt32(XConfigureMask.sibling)
                } else if request.above != 0 && request.above != managed.client {
                    report("ignoring ConfigureRequest with invalid sibling \(request.above) for window \(managed.client)")
                }
            }
            XConfigureWindow(display, managed.frame, configureMask, &changes)
            // TopIf and Opposite may have put the frame over the panel.
            if managed.fullscreenGeometry == nil, request.detail == 2 || request.detail == 4 { raiseDocks() }
            if request.detail == 0 || request.detail == 1 {
                let leader = transientLeader(of: managed)
                let family = transientTree(of: leader)
                let familyIDs = Set(family.map(\.client))
                let siblingClient = windows[request.above]?.client ?? clientForFrame[request.above]
                if let siblingClient, let sibling = windows[siblingClient], !familyIDs.contains(sibling.client) {
                    restack(family, relativeTo: sibling, below: request.detail == 1)
                } else if request.above == 0 || (siblingClient.map({ familyIDs.contains($0) }) == true) {
                    if request.detail == 0 {
                        raiseTransientFamily(leader)
                    } else {
                        lowerTransientFamily(leader)
                    }
                }
            }
            publishClientStackingList()
        }
        // The client is reparented inside a manager-owned frame and its X
        // border is intentionally kept at zero. Keep the original border
        // captured at manage time so unmanage restores the actual client
        // decoration instead of a denied ConfigureRequest value.
    }

    func handleExpose(_ event: XExposeEvent) {
        guard event.count == 0, let managed = clientForFrame[event.window].flatMap({ windows[$0] }) else { return }
        present(managed)
    }

    func handleProperty(_ event: XPropertyEvent) {
        if let bridge = cdeBridge, event.window == bridge.window {
            for command in bridge.requests(for: event) {
                switch command {
                case .goTo(let name):
                    if let index = bridge.workspaceIndex(named: name) {
                        selectWorkspace(index)
                    } else {
                        report("unknown CDE workspace: \(name)")
                    }
                case .action(let action):
                    execute(action, for: activeClient.flatMap { windows[$0] }, timestamp: lastUserTime)
                }
            }
            return
        }
        if desktopWindows.contains(event.window) {
            if event.atom == netWmStrut || event.atom == netWmStrutPartial {
                updateWorkarea()
            }
            return
        }
        if event.window == root, commandAtom(event.atom) != nil {
            processClientCommandProperty(event.atom)
            return
        }
        guard let managed = windows[event.window] else { return }
        if event.atom == Atom(39) || event.atom == netWmName {
            managed.title = readTitle(managed.client)
            draw(managed)
            managed.icon?.update(title: managed.title)
            invalidateFrontPanel()
            if managed.minimized {
                iconBoxes[managed.workspace ?? workspaces.current]?.add(
                    client: managed.client,
                    title: managed.title,
                    pixmap: managed.iconPixmap,
                    mask: managed.iconMask,
                    minimumSize: resources.iconImageMinimum ?? (16, 16),
                    maximumSize: resources.iconImageMaximum ?? (50, 50),
                    foreground: managed.clientResources.iconImageForeground,
                    background: managed.clientResources.iconImageBackground
                )
            }
        } else if event.atom == atoms["_NET_WM_ICON"] {
            loadTitleIcon(managed)
            draw(managed)
        } else if event.atom == wmNormalHints {
            loadSizeHints(for: managed)
            let metrics = managed.policy.metrics
            if managed.fullscreenGeometry != nil || managed.restoreGeometry != nil {
                if managed.fullscreenGeometry != nil && managed.restoreGeometry == nil,
                   let saved = managed.fullscreenGeometry {
                    managed.fullscreenGeometry = constrainedRestoreGeometry(saved, metrics: metrics,
                                                                            constraints: managed.sizeConstraints,
                                                                            gravity: managed.windowGravity)
                } else if let saved = managed.restoreGeometry {
                    managed.restoreGeometry = constrainedRestoreGeometry(saved, metrics: metrics,
                                                                          constraints: managed.sizeConstraints,
                                                                          gravity: managed.windowGravity)
                }
                if managed.fullscreenGeometry == nil { resizeMaximized(managed) }
                draw(managed)
            } else {
                let old = currentFrameRect(managed)
                let constrained = managed.sizeConstraints.constrain(
                    width: managed.clientWidth,
                    height: managed.clientHeight
                )
                if constrained.width != managed.clientWidth || constrained.height != managed.clientHeight {
                    managed.clientWidth = constrained.width
                    managed.clientHeight = constrained.height
                    let width = managed.layout.frameWidth
                    let height = managed.layout.frameHeight
                    let adjusted = gravityAnchoredFrame(old, width: width, height: height,
                                                        gravity: managed.windowGravity)
                    applyGeometry(managed, frame: adjusted)
                    draw(managed)
                }
            }
            publishAllowedActions(managed)
        } else if event.atom == wmHints {
            managed.cachedAcceptsInput = nil
            loadWMHints(for: managed)
            repairActiveFocusIfNeeded(managed)
        } else if event.atom == wmProtocols {
            managed.cachedProtocols = nil
            repairActiveFocusIfNeeded(managed)
        } else if event.atom == smClientId || event.atom == wmClientId || event.atom == wmCommand {
            managed.cachedSessionIdentity = nil
        } else if event.atom == dtWorkspaceHints {
            loadWorkspaceHints(for: managed)
        } else if event.atom == motifWmHints {
            updateMotifPolicy(managed)
        } else if event.atom == atoms["_GTK_FRAME_EXTENTS"] {
            // GTK drops the shadow once it sees the window maximized or
            // fullscreen: fit the new size to the screen again.
            if managed.fullscreenGeometry != nil {
                resizeFullscreen(managed)
                draw(managed)
            } else if managed.restoreGeometry != nil {
                resizeMaximized(managed)
                draw(managed)
            }
        } else if event.atom == wmTransientFor {
            updateMotifPolicy(managed)
            resolveTransientRelationships()
            if isVisible(managed) && !managed.minimized {
                raiseTransientFamily(managed)
            }
        } else if event.atom == wmColormapWindows {
            loadColormapWindows(for: managed)
        } else if event.atom == netWmDesktop {
            let requestedWorkspace = readWorkspace(managed.client)
            // PropertyNotify for the value this WM just wrote: nothing changed.
            if requestedWorkspace.found,
               let published = managed.publishedWorkspace,
               published.desktop == requestedWorkspace.index {
                return
            }
            managed.workspace = requestedWorkspace.found ? requestedWorkspace.index : workspaces.current
            managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
            publishWindowWorkspace(managed)
            updateVisibility(managed)
            reconcileActiveWindow()
        }
    }

    func handleUnmap(_ event: XUnmapEvent) {
        if event.event == root, desktopWindows.remove(event.window) != nil {
            externalDocks.remove(event.window)
            backgroundWindows.remove(event.window)
            publishClientList()
            updateWorkarea()
            return
        }
        // The client selected StructureNotify on itself and its frame selected
        // SubstructureNotify. Xlib can therefore deliver the same withdrawal
        // through either event field. Handle both, while ignoring synthetic
        // unmaps generated by a parent ConfigureWindow operation. unmanage()
        // is idempotent through the lifecycle state, so the duplicate is safe.
        guard event.from_configure == 0,
              let managed = windows[event.window],
              event.window == managed.client,
              event.event == managed.client || event.event == managed.frame else { return }
        // A client that exits is unmapped and destroyed in one go. When its
        // DestroyNotify is already queued, skip the withdraw path (reparent
        // to root, WM_STATE, save-set) that would only produce BadWindow
        // errors against a dead window. The event is put back untouched.
        var destroyEvent = XEvent()
        let alreadyDestroyed = XCheckTypedWindowEvent(
            display, managed.client, XEventKind.destroyNotify, &destroyEvent
        ) != 0
        if alreadyDestroyed { XPutBackEvent(display, &destroyEvent) }
        unmanage(managed, destroyed: alreadyDestroyed)
    }

    func handleReparent(_ event: XReparentEvent) {
        guard let managed = windows[event.window], event.parent != managed.frame else { return }
        // Match C WmCEvent.c/WmManage.c: discard the stale frame and withdraw
        // the client when it has been reparented away from our client frame.
        unmanage(managed, destroyed: false)
    }

    func handleClientMessage(_ event: XClientMessageEvent) {
        if event.window == root, event.message_type == signalShutdown {
            shouldQuit = true
            return
        }
        if commandAtom(event.message_type) != nil {
            processClientCommandMessage(event)
            return
        }
        if event.message_type == netCurrentDesktop, event.window == root {
            selectWorkspace(Int(event.data.l.0))
            return
        }
        if event.window == root, event.message_type == atoms["_NET_SHOWING_DESKTOP"] {
            setShowingDesktop(event.data.l.0 != 0)
            return
        }
        guard let managed = windows[event.window] else { return }
        if event.message_type == wmSaveYourself || (event.message_type == wmProtocols
            && Atom(event.data.l.0) == wmSaveYourself) {
            // A client-side save notification must only persist our window
            // state. Broadcasting WM_SAVE_YOURSELF from saveSession() would
            // send the same message back to every client, including the
            // sender, creating an unbounded ClientMessage/event loop.
            saveSession()
            return
        }
        if event.message_type == wmChangeState {
            if event.data.l.0 == 3 { minimize(managed) } else if event.data.l.0 == 1 { activate(managed) }
            return
        }
        if event.message_type == motifWmMessages && Atom(event.data.l.0) == motifWmOffset {
            sendClientOffsetMessage(managed)
            return
        }
        if event.message_type == netActiveWindow {
            activate(managed, timestamp: Time(truncatingIfNeeded: event.data.l.1))
            return
        }
        if event.message_type == netWmDesktop {
            let requested = Int(event.data.l.0)
            managed.workspace = requested == Int(UInt32.max) || requested == -1
                ? nil
                : (workspaces.contains(requested) ? requested : managed.workspace)
            managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
            publishWindowWorkspace(managed)
            updateVisibility(managed)
            reconcileActiveWindow()
            return
        }
        if event.message_type == netCloseWindow {
            requestClose(managed)
            return
        }
        if event.message_type == netRestackWindow {
            let detail = Int(event.data.l.2)
            if detail == 0 { raiseTransientFamily(managed) } else { lowerWindow(managed.frame) }
            publishClientStackingList()
            return
        }
        if event.message_type == netRequestFrameExtents {
            publishFrameExtents(managed)
            return
        }
        if event.message_type == netMoveresizeWindow {
            handleMoveResizeWindow(event, managed: managed)
            return
        }
        if event.message_type == atoms["_NET_WM_MOVERESIZE"] {
            handleWmMoveResize(event, managed: managed)
            return
        }
        if event.message_type == netWmPing {
            var reply = XEvent()
            reply.xclient = event
            reply.xclient.window = root
            XSendEvent(display, root, 0, 1 << 20, &reply)
            return
        }
        if event.message_type == wmProtocols && Atom(event.data.l.0) == netWmPing {
            return
        }
        if event.message_type == netWmState {
            let action = event.data.l.0
            updateEwmhState(managed, atom: Atom(event.data.l.1), action: action)
            updateEwmhState(managed, atom: Atom(event.data.l.2), action: action)
            publishWindowState(managed)
        }
    }

    func updateEwmhState(_ managed: ManagedWindow, atom: Atom, action: Int) {
        guard atom != 0, (0...2).contains(action) else { return }
        func requested(_ enabled: Bool) -> Bool {
            action == 1 || (action == 2 && !enabled)
        }
        if atom == netWmStateMaximizedVert || atom == netWmStateMaximizedHorz {
            if requested(managed.restoreGeometry != nil) { maximize(managed) } else { restore(managed) }
        } else if atom == netWmStateHidden {
            if requested(managed.minimized) { minimize(managed) } else { activate(managed) }
        } else if atom == netWmStateAbove {
            managed.alwaysOnTop = requested(managed.alwaysOnTop)
            if managed.alwaysOnTop { managed.alwaysBelow = false; raiseTransientFamily(managed) }
        } else if atom == netWmStateBelow {
            managed.alwaysBelow = requested(managed.alwaysBelow)
            if managed.alwaysBelow { managed.alwaysOnTop = false; lowerWindow(managed.frame) }
        } else if atom == netWmStateFullscreen {
            setFullscreen(managed, requested(managed.fullscreenGeometry != nil))
        } else if atom == atoms["_NET_WM_STATE_STICKY"] {
            setSticky(managed, requested(managed.workspace == nil))
        } else if atom == netWmStateSkipTaskbar {
            managed.skipTaskbar = requested(managed.skipTaskbar)
            invalidateFrontPanel()
        } else if atom == atoms["_NET_WM_STATE_SKIP_PAGER"] {
            managed.skipPager = requested(managed.skipPager)
        } else if atom == netWmStateDemandsAttention {
            managed.demandsAttention = requested(managed.demandsAttention)
            draw(managed)
        } else if atom == netWmStateModal {
            managed.modal = requested(managed.modal)
            installModalGrab()
        }
        if atom == netWmStateAbove || atom == netWmStateBelow {
            publishClientStackingList()
        }
    }
}
