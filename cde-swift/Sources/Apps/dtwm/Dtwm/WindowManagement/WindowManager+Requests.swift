import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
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
            invalidateStacking()
        }
        // The client is reparented inside a manager-owned frame and its X
        // border is intentionally kept at zero. Keep the original border
        // captured at manage time so unmanage restores the actual client
        // decoration instead of a denied ConfigureRequest value.
    }

    func handleClientMessage(_ event: XClientMessageEvent) {
        if event.window == root, event.message_type == known.signalShutdown {
            shouldQuit = true
            return
        }
        if commandAtom(event.message_type) != nil {
            processClientCommandMessage(event)
            return
        }
        if event.message_type == known.netCurrentDesktop, event.window == root {
            selectWorkspace(Int(event.data.l.0))
            return
        }
        if event.window == root, event.message_type == atoms["_NET_SHOWING_DESKTOP"] {
            setShowingDesktop(event.data.l.0 != 0)
            return
        }
        guard let managed = windows[event.window] else { return }
        if event.message_type == known.wmSaveYourself || (event.message_type == known.wmProtocols
            && Atom(event.data.l.0) == known.wmSaveYourself) {
            // A client-side save notification must only persist our window
            // state. Broadcasting WM_SAVE_YOURSELF from saveSession() would
            // send the same message back to every client, including the
            // sender, creating an unbounded ClientMessage/event loop.
            saveSession()
            return
        }
        if event.message_type == known.wmChangeState {
            if event.data.l.0 == 3 { minimize(managed) } else if event.data.l.0 == 1 { activate(managed) }
            return
        }
        if event.message_type == known.motifWmMessages && Atom(event.data.l.0) == known.motifWmOffset {
            sendClientOffsetMessage(managed)
            return
        }
        if event.message_type == known.netActiveWindow {
            activate(managed, timestamp: Time(truncatingIfNeeded: event.data.l.1))
            return
        }
        if event.message_type == known.netWmDesktop {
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
        if event.message_type == known.netCloseWindow {
            requestClose(managed)
            return
        }
        if event.message_type == known.netRestackWindow {
            let detail = Int(event.data.l.2)
            if detail == 0 { raiseTransientFamily(managed) } else { lowerWindow(managed.frame) }
            invalidateStacking()
            return
        }
        if event.message_type == known.netRequestFrameExtents {
            publishFrameExtents(managed)
            return
        }
        if event.message_type == known.netMoveresizeWindow {
            handleMoveResizeWindow(event, managed: managed)
            return
        }
        if event.message_type == atoms["_NET_WM_MOVERESIZE"] {
            handleWmMoveResize(event, managed: managed)
            return
        }
        if event.message_type == known.netWmPing {
            var reply = XEvent()
            reply.xclient = event
            reply.xclient.window = root
            XSendEvent(display, root, 0, 1 << 20, &reply)
            return
        }
        if event.message_type == known.wmProtocols && Atom(event.data.l.0) == known.netWmPing {
            return
        }
        if event.message_type == known.netWmState {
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
        if atom == known.netWmStateMaximizedVert || atom == known.netWmStateMaximizedHorz {
            if requested(managed.restoreGeometry != nil) { maximize(managed) } else { restore(managed) }
        } else if atom == known.netWmStateHidden {
            if requested(managed.minimized) { minimize(managed) } else { activate(managed) }
        } else if atom == known.netWmStateAbove {
            managed.alwaysOnTop = requested(managed.alwaysOnTop)
            if managed.alwaysOnTop { managed.alwaysBelow = false; raiseTransientFamily(managed) }
        } else if atom == known.netWmStateBelow {
            managed.alwaysBelow = requested(managed.alwaysBelow)
            if managed.alwaysBelow { managed.alwaysOnTop = false; lowerWindow(managed.frame) }
        } else if atom == known.netWmStateFullscreen {
            setFullscreen(managed, requested(managed.fullscreenGeometry != nil))
        } else if atom == atoms["_NET_WM_STATE_STICKY"] {
            setSticky(managed, requested(managed.workspace == nil))
        } else if atom == known.netWmStateSkipTaskbar {
            managed.skipTaskbar = requested(managed.skipTaskbar)
            invalidateFrontPanel()
        } else if atom == atoms["_NET_WM_STATE_SKIP_PAGER"] {
            managed.skipPager = requested(managed.skipPager)
        } else if atom == known.netWmStateDemandsAttention {
            managed.demandsAttention = requested(managed.demandsAttention)
            draw(managed)
        } else if atom == known.netWmStateModal {
            managed.modal = requested(managed.modal)
            installModalGrab()
        }
        if atom == known.netWmStateAbove || atom == known.netWmStateBelow {
            invalidateStacking()
        }
    }
}
