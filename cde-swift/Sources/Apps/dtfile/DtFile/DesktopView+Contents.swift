import CDEGeometry
import DesktopModel
import CDEWork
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
    // MARK: Contents

    /// Something changed in the desktop folder, the trash or the settings.
    func refresh() {
        if let current = DesktopSettings.load(from: settingsFile), current != settings {
            let old = settings
            settings = current
            if old.wallpaper != current.wallpaper || old.wallpaperMode != current.wallpaperMode
                || old.color != current.color { loadBackground() }
        }
        reload()
    }

    func reload() {
        let order = SortSpec(order: DtFileCore.SortOrder(rawValue: settings.sortOrder) ?? .alphabetical)
        let listed = (try? DirectoryListing.read(directory, sort: order)) ?? []
        let entries = Self.foldersFirst(listed.filter { $0.name != ".." })
        let home = (actions.home as NSString).lastPathComponent
        let new = [
            Item(id: Self.homeID, title: home.isEmpty ? "Home" : home, icon: "user-home|folder", entry: nil),
            Item(id: Self.trashID, title: "Trash",
                 icon: actions.trash.isEmpty ? "user-trash|Dttrsh" : "user-trash-full|user-trash|Fptrsh7", entry: nil),
        ] + entries.map { entry in
            // Launchers show the program's name and icon.
            if let application = FileActions.application(entry) {
                return Item(id: Self.id(entry.name), title: application.name,
                            icon: LaunchMenuModel.applicationIcon(application), entry: entry)
            }
            return Item(id: Self.id(entry.name), title: entry.name,
                        icon: FileIcon.key(for: entry, home: actions.home), entry: entry)
        }
        guard new != items else { return }
        items = new
        let ids = Set(items.map(\.id))
        selected.formIntersection(ids)
        if let name = focused, !ids.contains(name) { focused = nil }
        if let renaming = rename, !ids.contains(renaming.id) { rename = nil }
        updateLayout()
        surface.invalidate()
    }

    private static func foldersFirst(_ entries: [FileEntry]) -> [FileEntry] {
        entries.filter(\.isDirectory) + entries.filter { !$0.isDirectory }
    }

    func updateLayout() {
        if layout.cells.isEmpty { layout = DesktopLayout(columns: 1, rows: 1, cells: settings.icons) }
        layout.update(names: items.map(\.id), columns: (workarea.width - 2 * Self.margin) / Self.cellWidth,
                      rows: (workarea.height - 2 * Self.margin) / Self.cellHeight)
        saveLayout()
    }

    func saveLayout() {
        guard settings.icons != layout.cells else { return }
        // The background chooser writes the same file.
        var current = DesktopSettings.load(from: settingsFile) ?? settings
        current.icons = layout.cells
        current.sortOrder = settings.sortOrder
        settings.icons = layout.cells
        try? current.save(to: settingsFile)
    }

    /// An operation finished; `paths` are its new files.
    func arrived(_ paths: [String]) {
        let ids = paths.filter { ($0 as NSString).deletingLastPathComponent == directory }
            .map { Self.id(($0 as NSString).lastPathComponent) }
        if let cell = arrival, !ids.isEmpty {
            // Known before the listing is read, so they go straight there.
            layout.place(ids, near: cell)
        }
        arrival = nil
        reload()
        if !ids.isEmpty {
            selected = Set(ids)
            focused = ids.last
            saveLayout()
            surface.invalidate()
        }
    }

    func arrange(by order: DtFileCore.SortOrder) {
        settings.sortOrder = order.rawValue
        reload()
        let spec = SortSpec(order: order)
        let names = Self.foldersFirst(spec.sorted(items.compactMap(\.entry))).map { Self.id($0.name) }
        layout.arrange([Self.homeID, Self.trashID] + names)
        saveLayout()
        surface.invalidate()
    }

    func updateWorkarea() {
        let values = context.properties.readLongs(from: context.root, property: context.atom("_NET_WORKAREA"),
                                                  type: XPredefinedAtom.cardinal, limit: 4)
        var area = PixelRect(x: 0, y: 0, width: surface.width, height: surface.height)
        if values.count == 4 {
            let reported = PixelRect(x: DisplayScale.logical(values[0]), y: DisplayScale.logical(values[1]),
                                     width: DisplayScale.logical(values[2]), height: DisplayScale.logical(values[3]))
                .intersection(area)
            if reported.width > Self.cellWidth, reported.height > Self.cellHeight { area = reported }
        }
        guard area != workarea else { return }
        workarea = area
        if !items.isEmpty { updateLayout() }
        surface.invalidate()
    }

    func loadBackground() {
        backgroundGeneration += 1
        let generation = backgroundGeneration
        let width = surface.width, height = surface.height
        let mode = WallpaperMode(rawValue: settings.wallpaperMode) ?? .fill
        let color = RGBColor(hex: settings.color)
        let top = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"]
        let path = settings.wallpaper ?? DesktopFolder.wallpaperDirectories(home: actions.home, installationTop: top)
            .map { $0 + "/default.jpg" }.first { FileManager.default.fileExists(atPath: $0) }
        let mailbox = context.mailbox
        BackgroundWork.run(qos: .userInitiated) { [weak self] in
            let image = WallpaperCache.wallpaper(path.flatMap { $0.isEmpty ? nil : $0 }, mode: mode, color: color,
                                               width: width, height: height)
            mailbox.post {
                guard let self, self.backgroundGeneration == generation else {
                    if let image { cairo_surface_destroy(image) }
                    return
                }
                if let old = self.background { cairo_surface_destroy(old) }
                self.background = image
                self.surface.invalidate()
            }
        }
    }
}
