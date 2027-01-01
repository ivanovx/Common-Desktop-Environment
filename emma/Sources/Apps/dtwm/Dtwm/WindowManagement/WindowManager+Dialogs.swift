import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Window menus and WM dialogs.
extension WindowManager {
    func showWorkspacePresence(for managed: ManagedWindow) {
        let dialog = workspacePresence?.dialog ?? WorkspacePresenceDialog(blitter: blitter, root: root, router: router)
        workspacePresence = (dialog, managed.client)
        let geometry = currentFrameRect(managed)
        dialog.show(
            title: managed.minimized ? "Icon: \(managed.title)" : "Window: \(managed.title)",
            workspaces: workspaces.names,
            current: workspaces.current,
            selected: managed.occupiedWorkspaces,
            x: DisplayScale.logical(geometry.x) + 24,
            y: DisplayScale.logical(geometry.y) + 32,
            screenWidth: DisplayScale.screenWidth(display, screen),
            screenHeight: DisplayScale.screenHeight(display, screen)
        )
    }

    func handleWorkspacePresenceButtonPress(_ event: XButtonEvent) -> Bool {
        guard let (dialog, client) = workspacePresence, dialog.windowID == event.window else { return false }
        switch dialog.handleButton(button: event.button, x: Int(event.x), y: Int(event.y)) {
        case .pending:
            break
        case .cancel:
            closeWorkspacePresence()
        case .apply(let selection):
            if let managed = windows[client] {
                applyWorkspacePresence(selection, to: managed)
            }
            closeWorkspacePresence()
        }
        return true
    }

    func closeWorkspacePresence() {
        workspacePresence?.dialog.close()
        workspacePresence = nil
    }

    func showInstantTitleDialog(for managed: ManagedWindow) {
        let dialog = instantTitle?.dialog ?? InstantTitleDialog(blitter: blitter, root: root, router: router)
        instantTitle = (dialog, managed.client)
        let geometry = currentFrameRect(managed)
        dialog.show(
            value: managed.title,
            x: DisplayScale.logical(geometry.x) + 32,
            y: DisplayScale.logical(geometry.y) + 44,
            screenWidth: DisplayScale.screenWidth(display, screen),
            screenHeight: DisplayScale.screenHeight(display, screen)
        )
    }

    func handleInstantTitleKeyPress(_ event: XKeyEvent) -> Bool {
        guard let dialog = instantTitle?.dialog, dialog.windowID == event.window else { return false }
        applyInstantTitleResult(dialog.handleKey(event))
        return true
    }

    func handleInstantTitleButtonPress(_ event: XButtonEvent) -> Bool {
        guard let dialog = instantTitle?.dialog, dialog.windowID == event.window else { return false }
        applyInstantTitleResult(dialog.handleButton(x: Int(event.x), y: Int(event.y)))
        return true
    }

    func handleVersionButtonPress(_ event: XButtonEvent) -> Bool {
        guard versionDialog?.window == event.window else { return false }
        _ = versionDialog?.handleButton(x: Int(event.x), y: Int(event.y))
        if versionDialog?.window == 0 { versionDialog = nil }
        return true
    }

    func applyInstantTitleResult(_ result: InstantTitleDialog.Result) {
        switch result {
        case .pending:
            break
        case .cancel:
            closeInstantTitleDialog()
        case .save(let title):
            if let client = instantTitle?.client, let managed = windows[client] {
                if title.isEmpty {
                    XDeleteProperty(display, client, known.netWmVisibleName)
                    XDeleteProperty(display, client, known.netWmVisibleIconName)
                    managed.title = readTitle(client)
                } else {
                    props.writeUtf8(title, to: client, property: known.netWmVisibleName)
                    props.writeUtf8(title, to: client, property: known.netWmVisibleIconName)
                    managed.title = title
                }
                draw(managed)
            }
            closeInstantTitleDialog()
        }
    }

    func closeInstantTitleDialog() {
        instantTitle?.dialog.close()
        instantTitle = nil
    }

    func openMenu(named name: String, for managed: ManagedWindow?, at point: (x: Int, y: Int)?) {
        guard managed?.policy.canShowMenu ?? true else { return }
        guard let spec = clientCommandMenus[name] ?? configuration.menus[name] else {
            report("unknown menu \(name)")
            return
        }
        closePopupMenu()
        let menuSpec = configuration.menus[name] == nil
            ? spec
            : expandClientCommands(in: spec, for: managed)
        let menu = PopupMenu(blitter: blitter, root: root, router: router, menu: menuSpec)
        popupMenu = menu
        popupTarget = managed
        let position = point ?? menuPosition(for: managed)
        if !menu.show(at: DisplayScale.logical(position.x), y: DisplayScale.logical(position.y)) {
            report("cannot grab keyboard for menu \(name)")
        }
    }

    private func expandClientCommands(in menu: MwmMenu, for managed: ManagedWindow?) -> MwmMenu {
        let client = managed.map { UInt32(truncatingIfNeeded: $0.client) }
        let expansion = ClientCommandMenu(expanding: menu, with: clientCommandRegistry, for: client)
        expansion.invalidCommands.forEach { report("invalid client command hierarchy for \($0)") }
        clientCommandMenus = expansion.submenus
        return expansion.menu
    }

    func menuPosition(for managed: ManagedWindow?) -> (x: Int, y: Int) {
        if let managed {
            let rect = currentFrameRect(managed)
            return (rect.x + managed.policy.metrics.border, rect.y + managed.policy.metrics.titleHeight)
        }
        let pointer = XPointer(display: display, root: root)
        return (pointer?.x ?? 0, pointer?.y ?? 0)
    }

    func handlePopupButtonPress(_ event: XButtonEvent) -> Bool {
        guard let popupMenu, event.window == popupMenu.window else { return false }
        let item = popupMenu.item(at: Int(event.y))
        if let item {
            performPopupItem(item, timestamp: event.time)
        }
        return true
    }

    func performPopupItem(_ item: MwmMenuItem, timestamp: Time) {
        switch item.action {
        case .separator, .title:
            return
        default:
            let target = popupTarget
            closePopupMenu()
            execute(item.action, for: target, timestamp: timestamp)
        }
    }

    func closePopupMenu() {
        popupMenu?.close()
        popupMenu = nil
        popupTarget = nil
    }
}
