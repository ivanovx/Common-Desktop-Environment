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
                handleButtonPress(event.xbutton)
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
            } else if desktopWindows.remove(event.xdestroywindow.window) {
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
            if let command = frontPanel?.handleSelectionNotify(event.xselection) {
                launch(command)
            }
        case XEventKind.colormapNotify:
            handleColormapNotify(event.xcolormap)
        default:
            break
        }
    }

    func handleExpose(_ event: XExposeEvent) {
        guard event.count == 0, let managed = clientForFrame[event.window].flatMap({ windows[$0] }) else { return }
        present(managed)
    }

    func handleProperty(_ event: XPropertyEvent) {
        if let bridge = edsBridge, event.window == bridge.window {
            runWorkspaceRequests(of: bridge, for: event)
            return
        }
        if desktopWindows.contains(event.window) {
            if event.atom == known.netWmStrut || event.atom == known.netWmStrutPartial {
                updateWorkarea()
            }
            return
        }
        if event.window == root, commandAtom(event.atom) != nil {
            processClientCommandProperty(event.atom)
            return
        }
        guard let managed = windows[event.window] else { return }
        if event.atom == Atom(39) || event.atom == known.netWmName {
            // Most programs set both properties, to the same text.
            let title = readTitle(managed.client)
            guard title != managed.title else { return }
            managed.title = title
            showTitle(of: managed)
        } else if event.atom == atoms["_NET_WM_ICON"] {
            loadTitleIcon(managed)
            draw(managed)
        } else if event.atom == known.wmNormalHints {
            applyChangedSizeHints(to: managed)
        } else if event.atom == known.wmHints {
            managed.cachedAcceptsInput = nil
            loadWMHints(for: managed)
            repairActiveFocusIfNeeded(managed)
        } else if event.atom == known.wmProtocols {
            managed.cachedProtocols = nil
            repairActiveFocusIfNeeded(managed)
        } else if event.atom == known.smClientId || event.atom == known.wmClientId || event.atom == known.wmCommand {
            managed.cachedSessionIdentity = nil
        } else if event.atom == known.dtWorkspaceHints {
            loadWorkspaceHints(for: managed)
        } else if event.atom == known.motifWmHints {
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
        } else if event.atom == known.wmTransientFor {
            managed.transientHint = readTransientFor(managed.client)
            updateMotifPolicy(managed)
            resolveTransientRelationships()
            if isVisible(managed) && !managed.minimized {
                raiseTransientFamily(managed)
            }
        } else if event.atom == known.wmColormapWindows {
            loadColormapWindows(for: managed)
        } else if event.atom == known.netWmDesktop {
            adoptRequestedWorkspace(managed)
        }
    }

    /// What programs ask of the workspaces through the EDS property.
    private func runWorkspaceRequests(of bridge: EdsWorkspaceBridge, for event: XPropertyEvent) {
        for command in bridge.requests(for: event) {
            switch command {
            case .goTo(let name):
                if let index = bridge.workspaceIndex(named: name) {
                    selectWorkspace(index)
                } else {
                    report("unknown EDS workspace: \(name)")
                }
            case .action(let action):
                execute(action, for: activeClient.flatMap { windows[$0] }, timestamp: lastUserTime)
            }
        }
    }

    /// Fits the window, or the size it returns to, to its new WM_NORMAL_HINTS.
    private func applyChangedSizeHints(to managed: ManagedWindow) {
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
    }

    /// Moves the window to the workspace in its _NET_WM_DESKTOP.
    private func adoptRequestedWorkspace(_ managed: ManagedWindow) {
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

    /// Paints a new title: at once, and then at most ten times a second.
    /// Some programs put a clock, a counter or an animation in it.
    private func showTitle(of managed: ManagedWindow) {
        guard !scheduler.isScheduled("titles") else {
            retitledWindows.insert(managed.client)
            return
        }
        draw(managed)
        invalidateFrontPanel()
        scheduler.schedule("titles", after: 0.1) { [unowned self] in
            guard !retitledWindows.isEmpty else { return }
            retitledWindows.compactMap { windows[$0] }.forEach { draw($0) }
            retitledWindows.removeAll(keepingCapacity: true)
            invalidateFrontPanel()
        }
    }

    func handleUnmap(_ event: XUnmapEvent) {
        if event.event == root, desktopWindows.remove(event.window) {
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

}
