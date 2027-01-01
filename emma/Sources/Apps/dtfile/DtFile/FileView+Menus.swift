import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

extension FileView {
    // MARK: - Менюта

    func openContextMenu(_ e: XButtonEvent) {
        let x = Int(e.x), y = Int(e.y), time = e.time
        var menu: [MenuItem]
        if let row = treeButtons.first(where: { $0.rect.contains(x: x, y: y) }) {
            guard let entry = FileClassifier.entry(atPath: row.path) else { return }
            menu = actions.menu(for: [entry], time: time) { [unowned self] in startRename($0.path) }
            // Преименуване и кошче само за това, което се вижда в изгледа.
            if !entries.contains(where: { $0.path == row.path && $0.name != ".." }) {
                menu.removeAll { ["Rename", "Move to Trash", "Cut"].contains($0.label) }
            }
        } else if let index = itemIndex(atX: x, y: y), entries[index].name != ".." {
            if !selected.contains(entries[index].name) { selected = [entries[index].name]; anchor = index }
            menu = actions.menu(for: selectedEntries, time: time) { [unowned self] in startRename($0.path) }
        } else if filePaneRect.contains(x: x, y: y) {
            selected = []
            menu = backgroundMenu(time)
        } else {
            return
        }
        needsRedraw = true
        context.openMenu(menu, x: Int(e.x_root), y: Int(e.y_root), time: time)
    }

    private func command(_ id: String, _ label: String, icon: String? = nil, shortcut: String? = nil,
                         enabled: Bool = true, checked: Bool = false, time: Time = 0) -> MenuItem {
        MenuItem(label, icon: icon, shortcut: shortcut, enabled: enabled, checked: checked) { [unowned self] in
            perform(id, time: time)
        }
    }

    private var viewItems: [MenuItem] {
        [command("view-icon", "Icons", checked: view == .largeIcon),
         command("view-brief", "Brief", checked: view == .smallIcon),
         command("view-detailed", "Detailed", checked: view == .attributes),
         command("view-custom", "Names Only", checked: view == .noIcon)]
    }

    private var sortItems: [MenuItem] {
        [command("sort-name", "By Name", checked: sort.order == .alphabetical),
         command("sort-type", "By Type", checked: sort.order == .fileType),
         command("sort-size", "By Size", checked: sort.order == .size),
         command("sort-date", "By Date", checked: sort.order == .date),
         .separator,
         command("dir", "Descending", checked: sort.direction == .descending)]
    }

    func backgroundMenu(_ time: Time) -> [MenuItem] {
        var menu: [MenuItem]
        if inTrash {
            menu = [command("empty", "Empty Trash", icon: "user-trash", enabled: !trash.isEmpty)]
        } else {
            menu = actions.creationMenu(in: currentPath, time: time) { [unowned self] in startRename($0) }
        }
        menu += [
            .separator,
            MenuItem("View", icon: "view-grid", children: viewItems),
            MenuItem("Sort", icon: "view-sort-ascending", children: sortItems),
            command("hidden", "Show Hidden Files", checked: filter.showHidden),
            command("select-all", "Select All", icon: "edit-select-all", shortcut: "Ctrl+A"),
            command("reread", "Refresh", icon: "view-refresh", shortcut: "F5"),
            .separator,
            command("terminal", "Open in Terminal", icon: "utilities-terminal|Dtterm"),
            command("properties", "Properties", icon: "document-properties", shortcut: "Alt+Enter"),
        ]
        return menu
    }

    func openMenu(_ button: Button, rootX: Int, rootY: Int, time: Time) {
        activeMenu = button.id
        needsRedraw = true
        redraw()
        context.openMenu(menuEntries(button.id, time), x: rootX + button.rect.x, y: rootY + menuH, time: time) {
            [unowned self] in
            activeMenu = nil
            needsRedraw = true
        }
    }

    private func menuEntries(_ id: String, _ time: Time) -> [MenuItem] {
        let any = !selectedEntries.isEmpty, one = selectedEntries.count == 1
        switch id {
        case "file":
            return [
                command("open", "Open", icon: "document-open", shortcut: "Enter", enabled: any),
                command("mkdir", "New Folder", icon: "folder-new|folder", enabled: !inTrash),
                command("mkfile", "New Text File", icon: "document-new", enabled: !inTrash),
                .separator,
                command("rename", "Rename", icon: "edit|document-edit", shortcut: "F2", enabled: one && !inTrash),
                inTrash ? command("restore", "Restore", icon: "edit-undo", enabled: any)
                    : command("delete", "Move to Trash", icon: "user-trash", shortcut: "Del", enabled: any),
                command("properties", "Properties", icon: "document-properties", shortcut: "Alt+Enter"),
                .separator,
                command("quit", "Close", icon: "application-exit", shortcut: "Ctrl+W"),
            ]
        case "edit":
            return [
                command("cut", "Cut", icon: "edit-cut", shortcut: "Ctrl+X", enabled: any, time: time),
                command("copy", "Copy", icon: "edit-copy", shortcut: "Ctrl+C", enabled: any, time: time),
                command("paste", "Paste", icon: "edit-paste", shortcut: "Ctrl+V",
                        enabled: context.clipboard.hasContent && !inTrash, time: time),
                .separator,
                command("select-all", "Select All", icon: "edit-select-all", shortcut: "Ctrl+A"),
            ]
        case "layout":
            return viewItems + [.separator] + sortItems
                + [.separator, command("hidden", "Show Hidden Files", checked: filter.showHidden)]
        case "commands":
            return [
                command("back", "Back", icon: "go-previous", enabled: !backHistory.isEmpty),
                command("forward", "Forward", icon: "go-next", enabled: !forwardHistory.isEmpty),
                command("up", "Up", icon: "go-up", shortcut: "Backspace"),
                command("home", "Home", icon: "user-home"),
                command("reread", "Rescan", icon: "view-refresh", shortcut: "F5"),
                .separator,
                command("terminal", "Open in Terminal", icon: "utilities-terminal|Dtterm"),
                command("trash", "Trash", icon: "user-trash"),
                command("empty", "Empty Trash", enabled: !trash.isEmpty),
                .separator,
                command("background", "Desktop Background…", icon: "image-x-generic"),
            ]
        case "help": return [command("about", "About dtfile", icon: "help-about")]
        default: return []
        }
    }
}
