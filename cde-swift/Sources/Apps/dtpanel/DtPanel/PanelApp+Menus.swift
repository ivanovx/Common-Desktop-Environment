import CCairo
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
    // MARK: - Подпанел

    func openPopup(box: Int, index: Int, from item: LayoutItem) {
        guard let node = config.boxes[box].controls[index].subpanel, !node.controls.isEmpty,
              let pc = XCanvas(display: canvas.display) else { return }
        let geo = PanelLayout.subpanel(node, metrics: metrics)

        let origin = DisplayScale.translate(canvas.display, from: canvas.window, to: canvas.root, x: 0, y: 0)
        let ry = origin?.y ?? 0
        var x = (origin?.x ?? 0) + item.rect.x
        var y = ry - geo.height
        x = max(0, min(x, canvas.screenWidth - geo.width))
        if y < 0 { y = ry + windowHeight }

        let mask = XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask
            | XConst.exposureMask | XConst.leaveWindowMask
        let win = pc.makeWindow(x: x, y: y, width: geo.width, height: geo.height,
                                overrideRedirect: true, eventMask: mask)
        pc.attach(window: win, width: geo.width, height: geo.height)
        XMapRaised(canvas.display, win)
        XGrabPointer(canvas.display, win, 1,
                     UInt32(XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask),
                     XConst.grabModeAsync, XConst.grabModeAsync, 0, 0, 0)
        popup = Popup(canvas: pc, node: node, cells: geo.cells, titleHeight: geo.titleHeight,
                      owner: item.kind, hover: nil)
        popupScene.invalidate()
        drawPopup()
        needsRedraw = true
    }

    func closePopup() {
        guard let p = popup else { return }
        XUngrabPointer(canvas.display, 0)
        XDestroyWindow(canvas.display, p.canvas.window)
        XFlush(canvas.display)
        p.canvas.close()
        popup = nil
        needsRedraw = true
    }

    func toggleStartMenu(from item: LayoutItem) {
        if launchMenu != nil {
            closeStartMenu()
            return
        }
        closePopup()
        let model = LaunchMenuModel()
        let entries = model.standardEntries(
            applications: applicationGroups, workspace: nil, about: nil,
            lockScreen: .custom(0),
            logOut: .custom(1)
        )
        let menu = CascadeMenu(blitter: blitter, root: canvas.root, router: router, entries: entries,
                               banner: LaunchMenuModel.bannerTitle,
                               screenWidth: canvas.screenWidth, screenHeight: canvas.screenHeight)
        let icons = menuIcons
        menu.iconProvider = { key, size in icons.surface(for: key, size: size) }
        launchModel = model
        launchMenu = menu
        let origin = DisplayScale.translate(canvas.display, from: canvas.window, to: canvas.root, x: 0, y: 0)
        if !menu.open(x: (origin?.x ?? 0) + item.rect.x, bottom: origin?.y ?? 0) {
            // Without the grab the menu could neither be used nor dismissed.
            report("не мога да прихвана показалеца за Launch менюто")
            closeStartMenu()
            return
        }
        preloadMenuIcons(entries)
        needsRedraw = true
    }

    /// The right button on the panel.
    func openPanelMenu(x: Int, time: Time) {
        closePopup()
        let model = LaunchMenuModel()
        let entries = [
            model.item("Task manager…", icon: nil, .command([LaunchMenuModel.desktopBinary("dttaskman")])),
            model.item("Control Panel…", icon: nil, .command([LaunchMenuModel.desktopBinary("dtcontrol")])),
        ]
        let menu = CascadeMenu(blitter: blitter, root: canvas.root, router: router, entries: entries,
                               screenWidth: canvas.screenWidth, screenHeight: canvas.screenHeight)
        (launchModel, launchMenu, isPanelMenu) = (model, menu, true)
        if !menu.open(x: x, bottom: canvas.screenHeight - windowHeight, time: time) { closeStartMenu() }
    }

    /// Decodes the menu icons on worker threads; open levels repaint when
    /// they arrive through the mailbox.
    private func preloadMenuIcons(_ entries: [CascadeMenuEntry]) {
        let mailbox = mailbox
        menuIcons.preload(LaunchMenuModel.iconKeys(entries), sizes: [22, 20],
                          deliver: { work in mailbox.post(work) },
                          completion: { [weak self] in self?.launchMenu?.refreshIcons() })
    }

    func closeStartMenu() {
        guard let menu = launchMenu else { return }
        menu.close()
        XFlush(canvas.display)
        launchMenu = nil
        launchModel = nil
        isPanelMenu = false
        needsRedraw = true
    }

    func isMenuWindow(_ window: Window) -> Bool {
        window == canvas.window || window == popup?.canvas.window || launchMenu?.owns(window) == true
    }

    /// Input while the Launch menu holds the grab; false lets the event through.
    func handleLaunchMenuEvent(_ ev: inout XEvent) -> Bool {
        guard let menu = launchMenu else { return false }
        let outcome: CascadeMenu.Outcome
        switch ev.type {
        case XConst.motionNotify:
            menu.pointerMoved(rootX: Int(ev.xmotion.x_root), rootY: Int(ev.xmotion.y_root))
            return true
        case XConst.buttonPress:
            outcome = menu.buttonPressed(rootX: Int(ev.xbutton.x_root), rootY: Int(ev.xbutton.y_root))
        case XConst.buttonRelease:
            outcome = menu.buttonReleased(rootX: Int(ev.xbutton.x_root), rootY: Int(ev.xbutton.y_root))
        case XConst.keyPress:
            let keysym = XKeycodeToKeysym(canvas.display, KeyCode(truncatingIfNeeded: ev.xkey.keycode), 0)
            let key: CascadeMenu.Key
            switch keysym {
            case XStringToKeysym("Up"): key = .up
            case XStringToKeysym("Down"): key = .down
            case XStringToKeysym("Left"): key = .left
            case XStringToKeysym("Right"): key = .right
            case XStringToKeysym("Return"), XStringToKeysym("KP_Enter"), XStringToKeysym("space"): key = .activate
            case XStringToKeysym("Escape"): key = .escape
            default: return true
            }
            outcome = menu.key(key)
        default:
            return false
        }
        switch outcome {
        case .none:
            break
        case .close:
            closeStartMenu()
        case .activate(let entry):
            let action = launchModel?.action(for: entry)
            closeStartMenu()
            switch action {
            case .application(let application):
                launch(application)
            case .command(let command):
                start(command)
            case .custom(let index):
                requestSession(index == 0 ? SessionRequest.lock : SessionRequest.exit)
            case .none:
                break
            }
        }
        return true
    }
}
