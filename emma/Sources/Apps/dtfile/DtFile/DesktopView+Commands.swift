import DesktopModel
import CCairo
import CX11
import DtFileCore
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

extension DesktopView {
    // MARK: Renaming

    func startRename(_ path: String) {
        guard let item = items.first(where: { $0.entry?.path == path }), let entry = item.entry else { return }
        select([item.id])
        focused = item.id
        rename = (item.id, path, TextEditor(fileName: entry.name, isDirectory: entry.isDirectory))
        surface.invalidate()
        XSetInputFocus(context.display, surface.window, 1, 0)
    }

    func editName(_ key: KeyStroke) {
        guard var current = rename else { return }
        surface.invalidate(renameRect(current.id, current.editor))
        switch current.editor.handle(key, context.textClipboard, paste: { [weak self] in
            guard let self, var current = rename else { return }
            current.editor.insert($0)
            rename = current
            surface.invalidate()
        }) {
        case .editing:
            rename = current
            surface.invalidate(renameRect(current.id, current.editor))
        case .commit:
            commitRename()
        case .cancel:
            rename = nil
            invalidate([current.id])
        }
    }

    func commitRename() {
        guard let current = rename else { return }
        rename = nil
        surface.invalidate()
        let name = current.editor.text
        guard !name.isEmpty, Self.id(name) != current.id else { return }
        // Keeps its place. Undone below if renaming fails.
        layout.rename(current.id, to: Self.id(name))
        if actions.rename(current.path, to: name) == nil {
            layout.rename(Self.id(name), to: current.id)
            updateLayout()
        }
    }

    // MARK: Commands

    func open(_ items: [Item]) {
        for item in items.prefix(16) {
            switch item.id {
            case Self.homeID: FileActions.launchFileManager(actions.home)
            case Self.trashID: FileActions.launchFileManager(actions.trash.directory)
            default: if let entry = item.entry { actions.open(entry) }
            }
        }
    }

    func showProperties() {
        if selectedPaths.isEmpty {
            actions.showProperties([selected.contains(Self.homeID) ? actions.home : directory])
        } else {
            actions.showProperties(selectedPaths)
        }
    }

    func openKeyboardMenu(_ time: Time) {
        let item = items.first { $0.id == focused && selected.contains($0.id) }
        let place = item.map { rect($0.id) } ?? workarea
        openMenu(x: place.x + 50, y: place.y + 40, on: item, time: time)
    }

    func openMenu(x: Int, y: Int, on item: Item?, time: Time) {
        let menu: [MenuItem]
        if let item, !item.isFile, selectedEntries.isEmpty {
            menu = specialMenu(item)
        } else if item != nil {
            menu = actions.menu(for: selectedEntries, time: time) { [unowned self] in startRename($0.path) }
        } else {
            arrival = cell(x: x, y: y)
            menu = backgroundMenu(time)
        }
        context.openMenu(menu, x: x, y: y, time: time)
    }

    private func specialMenu(_ item: Item) -> [MenuItem] {
        let open = MenuItem("Open", icon: "document-open", shortcut: "Enter") { [unowned self] in self.open([item]) }
        if item.id == Self.trashID {
            return [open, .separator,
                    MenuItem("Empty Trash", icon: "user-trash", enabled: !actions.trash.isEmpty) { [unowned self] in
                        actions.emptyTrash()
                    }]
        }
        return [
            open,
            MenuItem("Open in Terminal", icon: "utilities-terminal|Dtterm") { [unowned self] in
                actions.openTerminal(in: actions.home)
            },
            .separator,
            MenuItem("Properties", icon: "document-properties") { [unowned self] in
                actions.showProperties([actions.home])
            },
        ]
    }

    private func backgroundMenu(_ time: Time) -> [MenuItem] {
        let orders: [(String, DtFileCore.SortOrder)] = [("By Name", .alphabetical), ("By Type", .fileType), ("By Size", .size),
                                             ("By Date", .date)]
        return actions.creationMenu(in: directory, time: time) { [unowned self] in startRename($0) } + [
            .separator,
            MenuItem("Arrange Icons", icon: "view-grid", children: orders.map { name, order in
                MenuItem(name, checked: settings.sortOrder == order.rawValue) { [unowned self] in arrange(by: order) }
            }),
            MenuItem("Select All", icon: "edit-select-all", shortcut: "Ctrl+A") { [unowned self] in
                select(Set(items.map(\.id)))
            },
            MenuItem("Refresh", icon: "view-refresh", shortcut: "F5") { [unowned self] in refresh() },
            .separator,
            MenuItem("Open Desktop Folder", icon: "folder") { [unowned self] in
                FileActions.launchFileManager(directory)
            },
            MenuItem("Open in Terminal", icon: "utilities-terminal|Dtterm") { [unowned self] in
                actions.openTerminal(in: directory)
            },
            .separator,
            MenuItem("Change Background…", icon: "preferences-desktop-wallpaper|image-x-generic") { [unowned self] in
                actions.chooseBackground()
            },
        ]
    }
}
