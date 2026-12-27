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
        } else if event.atom == known.wmNormalHints {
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
            updateMotifPolicy(managed)
            resolveTransientRelationships()
            if isVisible(managed) && !managed.minimized {
                raiseTransientFamily(managed)
            }
        } else if event.atom == known.wmColormapWindows {
            loadColormapWindows(for: managed)
        } else if event.atom == known.netWmDesktop {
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

}
