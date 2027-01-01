import CCairo
import EDSGeometry
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

extension PanelApp {
    // MARK: - Събития

    func handle(_ ev: inout XEvent) {
        // The router converts by itself; everything else here is logical.
        if ev.type == XEventKind.expose, router.route(&ev) { return }
        DisplayScale.toLogical(&ev)
        if launchMenu != nil, handleLaunchMenuEvent(&ev) { return }
        switch ev.type {
        case XEventKind.expose:
            // The back buffer still has the pixels.
            let exposed = PixelRect(x: Int(ev.xexpose.x), y: Int(ev.xexpose.y), width: Int(ev.xexpose.width), height: Int(ev.xexpose.height))
            if ev.xexpose.window == canvas.window { canvas.present([exposed]) }

        case XEventKind.configureNotify:
            if ev.xconfigure.window == canvas.root {
                if canvas.screenResized(width: Int(ev.xconfigure.width), height: Int(ev.xconfigure.height)) {
                    relayoutIfNeeded(force: true)
                }
            } else if ev.xconfigure.window == canvas.window {
                let expectedY = Int32(canvas.screenHeight - windowHeight)
                if ev.xconfigure.x != 0 || ev.xconfigure.y != expectedY
                    || ev.xconfigure.width != Int32(windowWidth)
                    || ev.xconfigure.height != Int32(windowHeight) {
                    XMoveResizeWindow(canvas.display, canvas.window, 0, Int32(DisplayScale.physical(Int(expectedY))),
                                      UInt32(DisplayScale.physical(windowWidth)), UInt32(DisplayScale.physical(windowHeight)))
                }
            }

        case XEventKind.mapNotify:
            if ev.xmap.window == canvas.window {
                XRaiseWindow(canvas.display, canvas.window)
            } else if !isMenuWindow(ev.xmap.window) {
                scheduleWindowRefresh()
            }

        case XEventKind.unmapNotify:
            if ev.xunmap.window == canvas.window {
                // Ignore minimize/hide requests: the panel is a persistent dock.
                XMoveWindow(canvas.display, canvas.window, 0,
                            Int32(DisplayScale.physical(canvas.screenHeight - windowHeight)))
                XMapRaised(canvas.display, canvas.window)
            } else if !isMenuWindow(ev.xunmap.window) {
                scheduleWindowRefresh()
            }

        case XEventKind.destroyNotify:
            if !isMenuWindow(ev.xdestroywindow.window) {
                clientProperties[ev.xdestroywindow.window] = nil
                scheduleWindowRefresh()
            }

        case XEventKind.propertyNotify:
            if ev.xproperty.window == canvas.root {
                if workspaceRootAtoms.contains(ev.xproperty.atom) {
                    scheduleWindowRefresh(workspaces: true)
                } else if clientListRootAtoms.contains(ev.xproperty.atom) {
                    scheduleWindowRefresh()
                }
            } else if ev.xproperty.window == edsWmWindow,
                      edsWorkspaceAtoms.contains(ev.xproperty.atom)
                        || edsWorkspaceInfoAtoms.contains(ev.xproperty.atom) {
                scheduleWindowRefresh(workspaces: true)
            } else if clientProperties[ev.xproperty.window] != nil {
                if clientStateAtoms.contains(ev.xproperty.atom) {
                    clientProperties[ev.xproperty.window] = nil
                    scheduleWindowRefresh()
                } else if clientTitleAtoms.contains(ev.xproperty.atom) {
                    clientProperties[ev.xproperty.window]?.title = nil
                    scheduleTitleRefresh()
                }
            }

        case XEventKind.buttonPress:
            onButtonPress(ev.xbutton)

        case XEventKind.buttonRelease:
            onButtonRelease(ev.xbutton)

        default:
            break
        }
    }

    private func onButtonPress(_ e: XButtonEvent) {
        guard e.window == canvas.window else { return }
        if e.button == 3 { return openPanelMenu(x: Int(e.x_root), time: e.time) }
        let item = layout.item(at: Int(e.x), Int(e.y))
        guard e.button == 1, let it = item else { return }
        switch it.kind {
        case .activeWindow, .taskPage, .startButton:
            pressed = it.kind
            needsRedraw = true
        default:
            break
        }
    }

    private func onButtonRelease(_ e: XButtonEvent) {
        guard e.window == canvas.window else { return }
        let was = pressed
        pressed = nil
        needsRedraw = true
        guard e.button == 1, let item = layout.item(at: Int(e.x), Int(e.y)) else { return }

        switch item.kind {
        case .activeWindow(let i):
            if was == item.kind, clients.indices.contains(i) {
                if clients[i].isActive && !clients[i].isMinimized {
                    _ = XIconifyWindow(canvas.display, clients[i].window, canvas.screen)
                    XFlush(canvas.display)
                } else {
                    desktop.activate(clients[i].window)
                }
            }
        case .taskPage(let backward):
            if was == item.kind {
                let pageSize = max(1, layout.items.reduce(into: 0) { count, item in
                    if case .activeWindow = item.kind { count += 1 }
                })
                taskWindowOffset = max(0, min(
                    clients.count - pageSize,
                    taskWindowOffset + (backward ? -pageSize : pageSize)
                ))
                relayoutIfNeeded(force: true)
            }
        case .workspace(let i):
            if edsWmWindow != nil, i < edsWorkspaces.count,
               let name = desktop.name(of: Atom(edsWorkspaces[i])) {
                workspaces.goTo(name)
            } else {
                desktop.goToDesktop(i)
            }
        case .startButton:
            if was == item.kind { toggleStartMenu(from: item) }
        case .clock:
            break
        }
    }
}
