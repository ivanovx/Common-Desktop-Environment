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
        if workspacePresenceDialog == nil {
            workspacePresenceDialog = WorkspacePresenceDialog(blitter: blitter, root: root, router: router)
        }
        workspacePresenceTarget = managed.client
        let geometry = currentFrameRect(managed)
        workspacePresenceDialog?.show(
            title: managed.minimized ? "Icon: \(managed.title)" : "Window: \(managed.title)",
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            selected: managed.occupiedWorkspaces,
            x: DisplayScale.logical(geometry.x) + 24,
            y: DisplayScale.logical(geometry.y) + 32,
            screenWidth: DisplayScale.screenWidth(display, screen),
            screenHeight: DisplayScale.screenHeight(display, screen)
        )
    }

    func handleWorkspacePresenceButtonPress(_ event: XButtonEvent) -> Bool {
        guard workspacePresenceDialog?.windowID == event.window,
              let dialog = workspacePresenceDialog else { return false }
        switch dialog.handleButton(button: event.button, x: Int(event.x), y: Int(event.y)) {
        case .pending:
            break
        case .cancel:
            closeWorkspacePresence()
        case .apply(let selection):
            if let client = workspacePresenceTarget, let managed = windows[client] {
                for member in transientTree(of: transientLeader(of: managed)) {
                    for box in iconBoxes.values { box.remove(client: member.client) }
                }
                applyWorkspacePresence(selection, to: managed)
            }
            closeWorkspacePresence()
        }
        return true
    }

    func closeWorkspacePresence() {
        workspacePresenceDialog?.close()
        workspacePresenceDialog = nil
        workspacePresenceTarget = nil
    }

    func showInstantTitleDialog(for managed: ManagedWindow) {
        if instantTitleDialog == nil {
            instantTitleDialog = InstantTitleDialog(blitter: blitter, root: root, router: router)
        }
        instantTitleTarget = managed.client
        let geometry = currentFrameRect(managed)
        instantTitleDialog?.show(
            value: managed.title,
            x: DisplayScale.logical(geometry.x) + 32,
            y: DisplayScale.logical(geometry.y) + 44,
            screenWidth: DisplayScale.screenWidth(display, screen),
            screenHeight: DisplayScale.screenHeight(display, screen)
        )
    }

    func handleInstantTitleKeyPress(_ event: XKeyEvent) -> Bool {
        guard instantTitleDialog?.windowID == event.window,
              let dialog = instantTitleDialog else { return false }
        applyInstantTitleResult(dialog.handleKey(event))
        return true
    }

    func handleInstantTitleButtonPress(_ event: XButtonEvent) -> Bool {
        guard instantTitleDialog?.windowID == event.window,
              let dialog = instantTitleDialog else { return false }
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
            if let client = instantTitleTarget, let managed = windows[client] {
                if title.isEmpty {
                    XDeleteProperty(display, client, known.netWmVisibleName)
                    XDeleteProperty(display, client, known.netWmVisibleIconName)
                    managed.title = readTitle(client)
                } else {
                    writeUtf8(title, to: client, property: known.netWmVisibleName)
                    writeUtf8(title, to: client, property: known.netWmVisibleIconName)
                    managed.title = title
                }
                managed.icon?.update(title: managed.title)
                for box in iconBoxes.values { box.remove(client: client) }
                if managed.minimized { showIcon(for: managed) }
                draw(managed)
            }
            closeInstantTitleDialog()
        }
    }

    func closeInstantTitleDialog() {
        instantTitleDialog?.close()
        instantTitleDialog = nil
        instantTitleTarget = nil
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

    func expandClientCommands(in menu: MwmMenu, for managed: ManagedWindow?) -> MwmMenu {
        clientCommandMenus.removeAll()
        let client = managed.map { UInt32(truncatingIfNeeded: $0.client) }
        let commands = (managed.map {
            clientCommandRegistry.menuItems(for: UInt32(truncatingIfNeeded: $0.client))
        } ?? clientCommandRegistry.rootMenuItems()).filter { $0.isEnabled(for: client) }
        let templates = menu.items.enumerated().compactMap { index, item -> (Int, MwmMenuItem, String, [String])? in
            guard case .cci(let modifier, let entries) = item.action else { return nil }
            return (index, item, modifier, entries.map {
                String($0.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            })
        }
        func menuItem(
            for command: ClientCommand,
            template: MwmMenuItem?,
            cascade: Bool = false,
            ancestors: Set<UInt32> = []
        ) -> MwmMenuItem {
            let label = template.flatMap { $0.label == "DEFAULT_NAME" ? nil : $0.label }
                ?? command.label
            let children = commands.filter { $0.parent == command.id && !ancestors.contains($0.id) }
            var action = MwmAction.clientCommand(command.id)
            if cascade, !children.isEmpty {
                let submenuName = "__mwm_cci_\(command.id)"
                let visited = ancestors.union([command.id])
                let childrenItems = children.map {
                    menuItem(for: $0, template: nil, cascade: true, ancestors: visited)
                }
                clientCommandMenus[submenuName] = MwmMenu(name: submenuName, items: childrenItems)
                action = .menu(submenuName)
            }
            return MwmMenuItem(
                label: label,
                mnemonic: template?.mnemonic,
                accelerator: template?.accelerator,
                action: action
            )
        }
        guard !templates.isEmpty else {
            return MwmMenu(name: menu.name, items: menu.items + commands.map { menuItem(for: $0, template: nil) })
        }

        var matches: [Int: [MwmMenuItem]] = [:]
        for command in commands {
            guard let path = clientCommandPath(command) else { continue }
            let candidates = templates.filter { clientCommandPattern($0.3, matches: path) }
            let best = candidates.sorted { left, right in
                let leftWildcards = left.3.filter { $0 == "*" }.count
                let rightWildcards = right.3.filter { $0 == "*" }.count
                if leftWildcards != rightWildcards { return leftWildcards < rightWildcards }
                for (a, b) in zip(left.3, right.3) where (a == "*") != (b == "*") {
                    return a != "*"
                }
                return left.0 < right.0
            }.first
            guard let best, best.2 != "exclude" else { continue }
            let cascade = best.2 == "cascade" || best.2 == "delimit_cascade"
            matches[best.0, default: []].append(menuItem(for: command, template: best.1, cascade: cascade))
        }
        var items: [MwmMenuItem] = []
        for (index, item) in menu.items.enumerated() {
            guard case .cci(let modifier, _) = item.action else {
                items.append(item)
                continue
            }
            guard let expanded = matches[index], !expanded.isEmpty else { continue }
            let delimit = modifier == "delimit" || modifier == "delimit_inline" || modifier == "delimit_cascade"
            if delimit { items.append(MwmMenuItem(label: "", mnemonic: nil, accelerator: nil, action: .separator)) }
            items.append(contentsOf: expanded)
            if delimit { items.append(MwmMenuItem(label: "", mnemonic: nil, accelerator: nil, action: .separator)) }
        }
        return MwmMenu(name: menu.name, items: items)
    }

    func clientCommandPath(_ command: ClientCommand) -> [String]? {
        var path = [command.name]
        var parent = command.parent
        var visited: Set<UInt32> = [command.id]
        while parent != 0 {
            guard visited.insert(parent).inserted,
                  let ancestor = clientCommandRegistry.command(parent) else {
                report("invalid client command hierarchy for \(command.name)")
                return nil
            }
            path.append(ancestor.name)
            parent = ancestor.parent
        }
        return Array(path.reversed())
    }

    func clientCommandPattern(_ pattern: [String], matches path: [String]) -> Bool {
        func match(_ patternIndex: Int, _ pathIndex: Int) -> Bool {
            if patternIndex == pattern.count { return pathIndex == path.count }
            guard pathIndex < path.count else { return false }
            if pattern[patternIndex] == "*" {
                return (pathIndex..<path.count).contains { match(patternIndex + 1, $0 + 1) }
            }
            return pattern[patternIndex] == path[pathIndex] && match(patternIndex + 1, pathIndex + 1)
        }
        return match(0, 0)
    }

    func menuPosition(for managed: ManagedWindow?) -> (x: Int, y: Int) {
        if let managed {
            let rect = currentFrameRect(managed)
            return (rect.x + managed.policy.metrics.border, rect.y + managed.policy.metrics.titleHeight)
        }
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        _ = XQueryPointer(display, root, &rootWindow, &child, &rootX, &rootY, &childX, &childY, &mask)
        return (Int(rootX), Int(rootY))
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
