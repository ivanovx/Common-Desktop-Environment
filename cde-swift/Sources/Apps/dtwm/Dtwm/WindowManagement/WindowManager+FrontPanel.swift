import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Built-in front panel integration.
extension WindowManager {
    func frontPanelTasks() -> [FrontPanel.WindowTask] {
        clientListOrder.compactMap { client in
            guard let managed = windows[client], managed.showsInTaskbar else { return nil }
            return FrontPanel.WindowTask(
                window: client, title: managed.minimized ? "· \(managed.title)" : managed.title,
                active: managed.active, minimized: managed.minimized
            )
        }
    }

    func setupFrontPanel() {
        guard applicationIdentity == "dtwm", resources.useFrontPanel else { return }
        let panel = FrontPanel(display: display, root: root, visual: visual, screen: screen, blitter: blitter,
                               props: props)
        frontPanel = panel
        props.writeAtoms([known.netWmWindowTypeDock], to: panel.window, property: known.netWmWindowType)
        let screenWidth = Int(XDisplayWidth(display, screen))
        let height = DisplayScale.physical(panel.height)
        let strut = [0, 0, 0, height]
        let partial = [0, 0, 0, height, 0, 0, 0, 0, 0, 0, 0, screenWidth - 1]
        props.writeCardinals(strut, to: panel.window, property: known.netWmStrut)
        props.writeCardinals(partial, to: panel.window, property: known.netWmStrutPartial)
        loadApplicationCatalog()
        setupAppletTray(for: panel)
        setupSystemTray(in: panel)
        panel.show(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current
        )
        registerDesktopWindow(panel.window)
    }

    private func setupSystemTray(in panel: FrontPanel) {
        guard let tray = SystemTray(panel: panel.window, screen: screen, blitter: blitter, root: root,
                                    atoms: atoms, props: props) else {
            return report("another program shows the system tray")
        }
        // `render` lays the buttons out around the new width.
        tray.changed = { [weak self] in self?.frontPanel?.render() }
        systemTray = tray
        panel.systemTray = tray
    }

    /// `event` in logical pixels.
    func handleFrontPanelButtonPress(_ event: XButtonEvent) -> Bool {
        guard let frontPanel, frontPanel.containsWindow(event.window) else { return false }
        guard let control = frontPanel.control(at: Int(event.x), y: Int(event.y), in: event.window) else {
            if event.button == 3, event.window == frontPanel.window { openPanelMenu(event) }
            return true
        }
        if case .applet(let id) = control {
            handleAppletButton(id, event)
            return true
        }
        // The right button anywhere else on the panel opens its menu.
        if event.button == 3, event.window == frontPanel.window {
            openPanelMenu(event)
            return true
        }
        switch control {
        case .rootMenu:
            toggleLaunchMenu(time: event.time)
        case .version:
            execute(.version, for: nil, timestamp: event.time)
        case .workspace(let index):
            selectWorkspace(index)
        case .window(let client):
            guard event.button == 1, let managed = windows[client] else { break }
            // The button of the active window minimizes it, like dtpanel's.
            if managed.active && !managed.minimized {
                minimize(managed)
            } else {
                activate(managed, timestamp: event.time)
            }
        case .applet:
            break
        case .launch(let command):
            launch(command)
        case .subpanel(let controls):
            frontPanel.showSubpanel(controls, anchorX: Int(event.x_root))
        case .none:
            break
        }
        return true
    }
}
