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
    /// The programs for the Launch menu, now and whenever one is installed.
    func watchApplications() {
        applications.report = { [unowned self] in report("applications: \($0)") }
        applications.changed = { [unowned self] in menuIcons.forgetMissing() }
        applications.refresh()
    }

    func toggleStartMenu(from item: LayoutItem) {
        if launchMenu != nil {
            closeStartMenu()
            return
        }
        let model = LaunchMenuModel()
        let entries = model.standardEntries(
            applications: applications.groups, workspace: nil, about: nil,
            lockScreen: .custom(0),
            logOut: .custom(1)
        )
        let menu = CascadeMenu(blitter: blitter, root: canvas.root, router: router, entries: entries,
                               banner: LaunchMenuModel.banner(directories: iconDirectories),
                               screenWidth: canvas.screenWidth, screenHeight: canvas.screenHeight)
        let icons = menuIcons
        menu.iconProvider = { key, size in icons.surface(for: key, size: size) }
        launchModel = model
        launchMenu = menu
        let origin = DisplayScale.translate(canvas.display, from: canvas.window, to: canvas.root, x: 0, y: 0)
        if !menu.open(x: (origin?.x ?? 0) + item.rect.x, bottom: origin?.y ?? 0) {
            // Without the grab the menu could neither be used nor dismissed.
            report("cannot grab the pointer for the Launch menu")
            closeStartMenu()
            return
        }
        preloadMenuIcons(entries)
        needsRedraw = true
    }

    /// The right button on the panel.
    func openPanelMenu(x: Int, time: Time) {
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
        menuIcons.preload(LaunchMenuModel.icons(entries),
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
        window == canvas.window || launchMenu?.owns(window) == true
    }

    /// Input while the Launch menu holds the grab; false lets the event through.
    func handleLaunchMenuEvent(_ ev: inout XEvent) -> Bool {
        guard let (outcome, _) = launchMenu?.handle(&ev) else { return false }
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
                requestSession(index == 0 ? .lock : .exit)
            case .none:
                break
            }
        }
        return true
    }
}
