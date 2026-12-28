import CCairo
import CDEGeometry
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
            else if let p = popup, ev.xexpose.window == p.canvas.window { p.canvas.present([exposed]) }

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
            } else if ev.xproperty.window == cdeWmWindow,
                      cdeWorkspaceAtoms.contains(ev.xproperty.atom)
                        || cdeWorkspaceInfoAtoms.contains(ev.xproperty.atom) {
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

        case XEventKind.motionNotify:
            if let p = popup, ev.xmotion.window == p.canvas.window {
                let idx = p.cells.firstIndex(where: { $0.contains(x: Int(ev.xmotion.x), y: Int(ev.xmotion.y)) })
                if idx != p.hover { popup?.hover = idx; drawPopup() }
            }

        default:
            break
        }
    }

    private func onButtonPress(_ e: XButtonEvent) {
        // Подпанелът държи грабване на показалеца: затваря се при клик извън него.
        if let p = popup {
            if e.window == p.canvas.window,
               let idx = p.cells.firstIndex(where: { $0.contains(x: Int(e.x), y: Int(e.y)) }) {
                runSubpanelItem(p.node.controls[idx])
                if config.panel.subpanelUnpost { closePopup() }
                return
            }
            let owner = p.owner
            closePopup()
            if e.window == canvas.window, let item = layout.item(at: Int(e.x), Int(e.y)), item.kind == owner {
                return // клик върху същата стрелка само затваря подпанела
            }
            if e.window != canvas.window { return }
        }

        guard e.window == canvas.window else { return }
        if e.button == 3 { return openPanelMenu(x: Int(e.x_root), time: e.time) }
        let item = layout.item(at: Int(e.x), Int(e.y))
        guard e.button == 1, let it = item else { return }
        switch it.kind {
        case .control, .switchControl, .subpanelArrow, .activeWindow, .taskPage,
             .fileManager, .textEditor, .startButton:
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
        case .fileManager:
            if was == item.kind { launchFileManager(at: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) }
        case .textEditor:
            if was == item.kind { launchTextEditor() }
        case .workspace(let i):
            if cdeWmWindow != nil, i < cdeWorkspaces.count,
               let name = desktop.name(of: Atom(cdeWorkspaces[i])) {
                workspaces.goTo(name)
            } else {
                desktop.goToDesktop(i)
            }
        case .subpanelArrow(let b, let i):
            if was == item.kind { openPopup(box: b, index: i, from: item) }
        case .control(let b, let i):
            if was == item.kind { activate(config.boxes[b].controls[i].control, kind: item.kind) }
        case .switchControl(let i):
            if was == item.kind, let sw = config.workspaceSwitch { activate(sw.controls[i], kind: item.kind) }
        case .startButton:
            if was == item.kind { toggleStartMenu(from: item) }
        case .handle:
            break
        case .sideFrame, .clock:
            break
        }
    }

    /// `single_click` – действие при първия клик; `double_click` – втори клик до 500 ms.
    func activate(_ control: ControlSpec, kind: LayoutItem.Kind) {
        if config.panel.controlBehavior == .doubleClick {
            let now = Date()
            if let last = lastClick, last.kind == kind, now.timeIntervalSince(last.time) < 0.5 {
                lastClick = nil
            } else {
                lastClick = (kind, now)
                return
            }
        }
        runPush(control, key: animationKey(kind))
    }

    func animationKey(_ kind: LayoutItem.Kind) -> String {
        switch kind {
        case .control(let b, let i): return "c\(b).\(i)"
        case .switchControl(let i): return "s\(i)"
        default: return "x"
        }
    }
}
