import CDEWork
import CX11
import DtPanelCore
import DtwmCore
import Foundation
import MotifControls
import MotifDesktop
import MotifX11

// Launch menu of the built-in front panel: favourites, Applications by
// category, the .dtwmrc root menu, session commands.
extension WindowManager {
    /// Reads the .desktop catalog on a worker thread, then pre-decodes the
    /// menu icons in parallel, so the first click opens a complete menu.
    func loadApplicationCatalog() {
        let mailbox = mailbox
        BackgroundWork.run { [weak self] in
            var diagnostics: [String] = []
            let groups = DesktopApplicationCatalog().load(diagnostics: &diagnostics)
            mailbox.post {
                guard let self else { return }
                self.applicationGroups = groups
                // An open menu's tags index the current model; the next open
                // rebuilds it with the catalog.
                guard self.launchMenu == nil else { return }
                let (_, entries) = self.buildLaunchMenu()
                self.preloadLaunchIcons(entries)
            }
        }
    }

    func toggleLaunchMenu(time: Time) {
        if launchMenu != nil {
            closeLaunchMenu()
            return
        }
        closePopupMenu()
        closeAppletMenu()
        guard let frontPanel else { return }
        let (_, entries) = buildLaunchMenu()
        let menu = CascadeMenu(
            blitter: blitter, root: root, router: router, entries: entries, banner: LaunchMenuModel.bannerTitle,
            screenWidth: DisplayScale.screenWidth(display, screen), screenHeight: DisplayScale.screenHeight(display, screen)
        )
        let icons = desktopIcons
        menu.iconProvider = { key, size in icons.surface(for: key, size: size) }
        launchMenu = menu
        frontPanel.setLaunchPressed(true)
        let bottom = DisplayScale.screenHeight(display, screen) - frontPanel.height
        if !menu.open(x: 0, bottom: bottom, time: time) {
            // Without the grab the menu could neither be used nor dismissed.
            report("cannot grab the pointer for the Launch menu")
            closeLaunchMenu()
            return
        }
        preloadLaunchIcons(entries)
    }

    func closeLaunchMenu() {
        launchMenu?.close()
        launchMenu = nil
        frontPanel?.setLaunchPressed(false)
    }

    /// Input while the menu holds the grab. Returns false for events the
    /// menu does not consume (they take the normal path).
    func handleLaunchMenuEvent(_ event: inout XEvent) -> Bool {
        guard let menu = launchMenu, let (outcome, time) = cascadeInput(menu, &event) else { return false }
        switch outcome {
        case .none:
            break
        case .close:
            closeLaunchMenu()
        case .activate(let entry):
            let action = launchMenuModel?.action(for: entry)
            closeLaunchMenu()
            if let action { performLaunchAction(action, time: time) }
        }
        return true
    }

    /// Pointer and keys for an open cascade menu: nil for events it does
    /// not take, else what they did and their time.
    func cascadeInput(_ menu: CascadeMenu, _ event: inout XEvent) -> (CascadeMenu.Outcome, Time)? {
        switch event.type {
        case XEventKind.motionNotify:
            menu.pointerMoved(rootX: Int(event.xmotion.x_root), rootY: Int(event.xmotion.y_root))
            return (.none, event.xmotion.time)
        case XEventKind.buttonPress:
            return (menu.buttonPressed(rootX: Int(event.xbutton.x_root), rootY: Int(event.xbutton.y_root)),
                    event.xbutton.time)
        case XEventKind.buttonRelease:
            return (menu.buttonReleased(rootX: Int(event.xbutton.x_root), rootY: Int(event.xbutton.y_root)),
                    event.xbutton.time)
        case XEventKind.keyPress:
            let keysym = XKeycodeToKeysym(display, KeyCode(truncatingIfNeeded: event.xkey.keycode), 0)
            let key: CascadeMenu.Key
            switch keysym {
            case XStringToKeysym("Up"): key = .up
            case XStringToKeysym("Down"): key = .down
            case XStringToKeysym("Left"): key = .left
            case XStringToKeysym("Right"): key = .right
            case XStringToKeysym("Return"), XStringToKeysym("KP_Enter"), XStringToKeysym("space"): key = .activate
            case XStringToKeysym("Escape"): key = .escape
            default: return (.none, event.xkey.time)
            }
            return (menu.key(key), event.xkey.time)
        default:
            return nil
        }
    }

    private func performLaunchAction(_ action: LaunchMenuModel.Action, time: Time) {
        switch action {
        case .application(let application):
            if let error = DesktopLauncher.launch(application, terminal: [LaunchMenuModel.desktopBinary("dtterm"), "-e"]) {
                report("cannot start \(application.name): \(error)")
            }
        case .command(let command):
            if let error = DesktopLauncher.run(command) {
                report("cannot execute \(command.joined(separator: " ")): \(error)")
            }
        case .custom(let index):
            guard launchMenuWmActions.indices.contains(index) else { return }
            execute(launchMenuWmActions[index], for: nil, timestamp: time)
        }
    }

    /// Rebuilt on every open: cheap, and picks up .dtwmrc reloads.
    func buildLaunchMenu() -> (LaunchMenuModel, [CascadeMenuEntry]) {
        let model = LaunchMenuModel()
        launchMenuWmActions.removeAll()
        func wm(_ action: MwmAction) -> LaunchMenuModel.Action {
            launchMenuWmActions.append(action)
            return .custom(launchMenuWmActions.count - 1)
        }
        let workspace = configuration.menus[resources.rootMenu].flatMap {
            cascade(from: $0, label: "Workspace", icon: "Dtadskt|user-desktop", depth: 0, model: model, wm: wm)
        }
        let entries = model.standardEntries(
            applications: applicationGroups, workspace: workspace, about: wm(.version),
            lockScreen: wm(.lockDisplay), logOut: wm(.exitSession)
        )
        launchMenuModel = model
        return (model, entries)
    }

    /// A .dtwmrc menu as a cascade; nested f.menu entries become cascades.
    private func cascade(from menu: MwmMenu, label: String, icon: String?, depth: Int, model: LaunchMenuModel,
                         wm: (MwmAction) -> LaunchMenuModel.Action) -> CascadeMenuEntry? {
        guard depth < 4 else { return nil }
        var children: [CascadeMenuEntry] = []
        for item in menu.items {
            switch item.action {
            case .title, .nop:
                continue
            case .separator:
                if let last = children.last, case .separator = last.kind { continue }
                if !children.isEmpty { children.append(.separator()) }
            case .menu(let name):
                if let submenu = configuration.menus[name],
                   let entry = cascade(from: submenu, label: item.label, icon: nil, depth: depth + 1,
                                       model: model, wm: wm) {
                    children.append(entry)
                }
            default:
                children.append(model.item(item.label, icon: nil, wm(item.action)))
            }
        }
        if let last = children.last, case .separator = last.kind { children.removeLast() }
        guard !children.isEmpty else { return nil }
        return CascadeMenuEntry(label: label, iconKey: icon, kind: .submenu(children))
    }

    private func preloadLaunchIcons(_ entries: [CascadeMenuEntry]) {
        let mailbox = mailbox
        desktopIcons.preload(
            LaunchMenuModel.iconKeys(entries), sizes: [22, 20],
            deliver: { work in mailbox.post(work) },
            completion: { [weak self] in self?.launchMenu?.refreshIcons() }
        )
    }
}
