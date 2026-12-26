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

/// The desktop (`dtfile -desktop`): one window below all others that shows
/// the background and the files of `~/Desktop`, plus Home and Trash.
final class DesktopView: XEventTarget, FileDropTarget {
    private typealias Cell = DesktopLayout.Cell

    private struct Item: Equatable {
        /// "/name" for files (no file name contains a slash), otherwise
        /// ":home" or ":trash". Also the key of the saved icon place.
        let id: String
        let title: String
        let icon: String
        let entry: FileEntry?

        var isFile: Bool { entry != nil }
    }

    private static let homeID = ":home"
    private static let trashID = ":trash"
    private static func id(_ name: String) -> String { "/" + name }

    private enum Press {
        /// Button 1 went down on an icon.
        case item(id: String, x: Int, y: Int, wasSelected: Bool)
        /// Selecting with a rectangle; `base` was selected before (Ctrl).
        case band(x: Int, y: Int, base: Set<String>)
        /// Home or Trash is among the dragged icons: these only change
        /// their place, they are never handed to another window.
        case arrange(x: Int, y: Int)
    }

    private let context: AppContext
    private let actions: FileActions
    private let surface: ControlWindow
    private let directory: String
    private let settingsFile: String
    private var settings: DesktopSettings
    private var layout = DesktopLayout(columns: 1, rows: 1)
    private var items: [Item] = []
    private var selected = Set<String>()
    private var focused: String?
    private var press: Press?
    private var pointer = (x: 0, y: 0)
    private var lastClick: (id: String, time: Time)?
    private var dropHighlight: String?
    private var rename: (id: String, path: String, editor: TextEditor)?
    private var typed = (text: "", time: Time(0))
    /// Where the next new files should appear.
    private var arrival: Cell?
    private var watcher: FolderWatcher?

    private var background: OpaquePointer?
    private var backgroundGeneration = 0
    /// The pages of the wallpaper are in memory since the last pause.
    private var hasPainted = false
    private var workarea = PixelRect.zero

    private static let cellWidth = 100, cellHeight = 92, margin = 8, iconSize = 48

    /// nil when another desktop already runs on this screen.
    init?(context: AppContext) {
        self.context = context
        let selection = context.atom("_DT_DESKTOP_S\(context.screen)")
        guard XGetSelectionOwner(context.display, selection) == 0 else { return nil }
        actions = FileActions(context: context)
        directory = DesktopFolder.path(home: actions.home,
                                       configHome: ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"])
        settingsFile = DesktopSettings.defaultPath(home: actions.home)
        settings = DesktopSettings.load(from: settingsFile) ?? DesktopSettings()
        for folder in [directory, (settingsFile as NSString).deletingLastPathComponent, actions.trash.directory] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }

        surface = ControlWindow(
            blitter: context.blitter, parent: context.root, width: context.screenWidth, height: context.screenHeight,
            eventMask: XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.buttonMotion
                | XEventMask.keyPress | XEventMask.focusChange,
            background: UInt(settings.color), overrideRedirect: false, retainsPixels: false
        )
        let window = surface.window
        guard window != 0 else { return nil }
        context.describe(window, title: "Desktop", instance: "dtdesktop", className: "Dtdesktop")
        let properties = context.properties
        properties.writeAtoms([context.atom("_NET_WM_WINDOW_TYPE_DESKTOP")], to: window,
                              property: context.atom("_NET_WM_WINDOW_TYPE"))
        properties.writeAtoms(["_NET_WM_STATE_BELOW", "_NET_WM_STATE_STICKY", "_NET_WM_STATE_SKIP_TASKBAR",
                               "_NET_WM_STATE_SKIP_PAGER"].map(context.atom),
                              to: window, property: context.atom("_NET_WM_STATE"))
        properties.writeCardinal(0xFFFF_FFFF, to: window, property: context.atom("_NET_WM_DESKTOP"))
        XSetSelectionOwner(context.display, selection, window, 0)
        // The work area (screen minus panel) and the screen size.
        XSelectInput(context.display, context.root, XEventMask.propertyChange | XEventMask.structureNotify)
        context.router.register(window, self)
        context.router.register(context.root, self)
        context.drag.register(window, self)

        surface.paint = { [unowned self] in paint($0) }
        actions.changed = { [unowned self] created in arrived(created) }
        context.iconsChanged.append { [unowned self] in surface.invalidate() }
        context.clipboard.changed.append { [unowned self] in surface.invalidate() }
        context.beforeWait.append { [unowned self] in
            surface.commit()
            if hasPainted, let background { WallpaperCache.unload(background) }
            hasPainted = false
        }

        let watcher = FolderWatcher(context: context) { [unowned self] in refresh() }
        watcher.watch([directory, (settingsFile as NSString).deletingLastPathComponent, actions.trash.directory])
        self.watcher = watcher

        updateWorkarea()
        reload()
        surface.show(raised: false)
        XLowerWindow(context.display, window)
        loadBackground()
    }

    // MARK: Contents

    /// Something changed in the desktop folder, the trash or the settings.
    private func refresh() {
        if let current = DesktopSettings.load(from: settingsFile), current != settings {
            let old = settings
            settings = current
            if old.wallpaper != current.wallpaper || old.wallpaperMode != current.wallpaperMode
                || old.color != current.color { loadBackground() }
        }
        reload()
    }

    private func reload() {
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

    private func updateLayout() {
        if layout.cells.isEmpty { layout = DesktopLayout(columns: 1, rows: 1, cells: settings.icons) }
        layout.update(names: items.map(\.id), columns: (workarea.width - 2 * Self.margin) / Self.cellWidth,
                      rows: (workarea.height - 2 * Self.margin) / Self.cellHeight)
        saveLayout()
    }

    private func saveLayout() {
        guard settings.icons != layout.cells else { return }
        // The background chooser writes the same file.
        var current = DesktopSettings.load(from: settingsFile) ?? settings
        current.icons = layout.cells
        current.sortOrder = settings.sortOrder
        settings.icons = layout.cells
        try? current.save(to: settingsFile)
    }

    /// An operation finished; `paths` are its new files.
    private func arrived(_ paths: [String]) {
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

    private func arrange(by order: DtFileCore.SortOrder) {
        settings.sortOrder = order.rawValue
        reload()
        let spec = SortSpec(order: order)
        let names = Self.foldersFirst(spec.sorted(items.compactMap(\.entry))).map { Self.id($0.name) }
        layout.arrange([Self.homeID, Self.trashID] + names)
        saveLayout()
        surface.invalidate()
    }

    private func updateWorkarea() {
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

    private func loadBackground() {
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

    // MARK: Geometry

    private func cell(x: Int, y: Int) -> Cell {
        Cell(column: max(0, (x - workarea.x - Self.margin) / Self.cellWidth),
             row: max(0, (y - workarea.y - Self.margin) / Self.cellHeight))
    }

    private func rect(_ id: String) -> PixelRect {
        guard let cell = layout.cells[id] else { return .zero }
        return PixelRect(x: workarea.x + Self.margin + cell.column * Self.cellWidth,
                         y: workarea.y + Self.margin + cell.row * Self.cellHeight,
                         width: Self.cellWidth, height: Self.cellHeight)
    }

    private func iconRect(_ rect: PixelRect) -> PixelRect {
        PixelRect(x: rect.x + (rect.width - Self.iconSize) / 2, y: rect.y + 4, width: Self.iconSize,
                  height: Self.iconSize)
    }

    private func labelLines(_ title: String) -> [String] {
        TextLayout.wrap(title, width: Self.cellWidth - 8, size: 11, lines: 2)
    }

    private func labelRect(_ rect: PixelRect, _ lines: [String]) -> PixelRect {
        let width = Int((lines.map { TextLayout.width($0, size: 11) }.max() ?? 0).rounded(.up)) + 8
        return PixelRect(x: rect.x + (rect.width - width) / 2, y: rect.y + 56, width: width, height: lines.count * 15 + 3)
    }

    /// The icon or its label is hit, not the empty corners of its cell.
    private func item(x: Int, y: Int) -> Item? {
        items.first { item in
            let cell = rect(item.id)
            guard cell.contains(x: x, y: y) else { return false }
            return iconRect(cell).insetBy(-4, -4).contains(x: x, y: y)
                || labelRect(cell, labelLines(item.title)).contains(x: x, y: y)
        }
    }

    private func invalidate(_ ids: any Sequence<String>) {
        for id in ids { surface.invalidate(rect(id)) }
    }

    private func select(_ new: Set<String>) {
        guard new != selected else { return }
        invalidate(new.symmetricDifference(selected))
        selected = new
    }

    private var selectedEntries: [FileEntry] { items.filter { selected.contains($0.id) }.compactMap(\.entry) }
    private var selectedPaths: [String] { selectedEntries.map(\.path) }

    // MARK: Painting

    private func paint(_ cairo: OpaquePointer) {
        var left = 0.0, top = 0.0, right = 0.0, bottom = 0.0
        cairo_clip_extents(cairo, &left, &top, &right, &bottom)
        let clip = PixelRect(x: Int(left), y: Int(top), width: Int(right - left), height: Int(bottom - top))
        hasPainted = true
        if let background {
            cairo_set_source_surface(cairo, background, 0, 0)
            cairo_paint(cairo)
        } else {
            CairoDrawing.fill(cairo, clip, RGBColor(hex: settings.color))
        }
        var offset: (x: Int, y: Int)?
        if case .arrange(let x, let y) = press { offset = (pointer.x - x, pointer.y - y) }
        for item in items {
            let cell = rect(item.id)
            if !cell.intersection(clip).isEmpty { paint(item, in: cell, cairo, opacity: 1) }
            if let offset, selected.contains(item.id) {
                paint(item, in: PixelRect(x: cell.x + offset.x, y: cell.y + offset.y, width: cell.width,
                                          height: cell.height), cairo, opacity: 0.6)
            }
        }
        if case .band(let x, let y, _) = press {
            let band = bandRect(x, y)
            cairo_rectangle(cairo, Double(band.x) + 0.5, Double(band.y) + 0.5, Double(band.width - 1),
                            Double(band.height - 1))
            cairo_set_source_rgba(cairo, 0.19, 0.42, 0.77, 0.35)
            cairo_fill_preserve(cairo)
            cairo_set_source_rgb(cairo, 0.19, 0.42, 0.77)
            cairo_set_line_width(cairo, 1)
            cairo_stroke(cairo)
        }
        if let rename, !rect(rename.id).isEmpty {
            RenameField.paint(cairo, rename.editor, in: renameRect(rename.id, rename.editor))
        }
    }

    private func paint(_ item: Item, in cell: PixelRect, _ cairo: OpaquePointer, opacity: Double) {
        let isSelected = selected.contains(item.id) || dropHighlight == item.id
        let isCut = item.entry.map { context.clipboard.isCut($0.path) } ?? false
        let alpha = isCut ? opacity * 0.5 : opacity
        let icon = iconRect(cell)
        if let image = context.icon(item.icon, size: Self.iconSize) {
            cairo_set_source_surface(cairo, image, Double(icon.x), Double(icon.y))
            cairo_paint_with_alpha(cairo, alpha)
            if isSelected {
                cairo_set_source_rgba(cairo, 0.19, 0.42, 0.77, 0.45 * alpha)
                cairo_mask_surface(cairo, image, Double(icon.x), Double(icon.y))
            }
        }
        if item.entry?.isSymlink == true {
            // The shortcut arrow.
            let x = Double(icon.x), y = Double(icon.maxY - 14)
            cairo_rectangle(cairo, x + 0.5, y + 0.5, 13, 13)
            cairo_set_source_rgba(cairo, 1, 1, 1, alpha)
            cairo_fill_preserve(cairo)
            cairo_set_source_rgba(cairo, 0.2, 0.2, 0.2, alpha)
            cairo_set_line_width(cairo, 1)
            cairo_stroke(cairo)
            cairo_move_to(cairo, x + 4, y + 10)
            cairo_line_to(cairo, x + 9.5, y + 4.5)
            cairo_move_to(cairo, x + 5.5, y + 4.5)
            cairo_line_to(cairo, x + 9.5, y + 4.5)
            cairo_line_to(cairo, x + 9.5, y + 8.5)
            cairo_set_line_width(cairo, 1.5)
            cairo_stroke(cairo)
        }
        if rename?.id == item.id { return }
        let lines = labelLines(item.title)
        let label = labelRect(cell, lines)
        if isSelected {
            CairoDrawing.roundedRectangle(cairo, x: Double(label.x), y: Double(label.y), width: Double(label.width),
                                          height: Double(label.height), radius: 3)
            cairo_set_source_rgba(cairo, 0.19, 0.42, 0.77, alpha)
            cairo_fill(cairo)
        }
        CairoDrawing.font(cairo, size: 11)
        for (index, line) in lines.enumerated() {
            let x = (Double(cell.x) + (Double(cell.width) - TextLayout.width(line, size: 11)) / 2).rounded()
            let y = Double(label.y + 12 + index * 15)
            if !isSelected {
                // Readable on light and dark pictures alike.
                cairo_set_source_rgba(cairo, 0, 0, 0, 0.45 * alpha)
                for (dx, dy) in [(-1.0, 0.0), (1, 0), (0, -1), (0, 1), (1, 1)] {
                    CairoDrawing.showText(cairo, line, x: x + dx, y: y + dy)
                }
            }
            cairo_set_source_rgba(cairo, 1, 1, 1, alpha)
            CairoDrawing.showText(cairo, line, x: x, y: y)
        }
        if focused == item.id, hasFocus, !isSelected {
            cairo_rectangle(cairo, Double(label.x) + 0.5, Double(label.y) + 0.5, Double(label.width - 1),
                            Double(label.height - 1))
            cairo_set_source_rgba(cairo, 1, 1, 1, 0.8)
            cairo_set_line_width(cairo, 1)
            cairo_stroke(cairo)
        }
    }

    private var hasFocus = false

    private func renameRect(_ id: String, _ editor: TextEditor) -> PixelRect {
        let cell = rect(id)
        let width = min(260, max(Self.cellWidth - 4, Int(TextLayout.width(editor.text, size: 11)) + 18))
        let x = max(2, min(surface.width - width - 2, cell.x + (cell.width - width) / 2))
        return PixelRect(x: x, y: cell.y + 55, width: width, height: 21)
    }

    private func bandRect(_ x: Int, _ y: Int) -> PixelRect {
        PixelRect(x: min(x, pointer.x), y: min(y, pointer.y), width: abs(x - pointer.x) + 1,
                  height: abs(y - pointer.y) + 1)
    }

    // MARK: Events

    func handle(_ event: inout XEvent) -> Bool {
        if event.xany.window == context.root { return handleRoot(event) }
        switch event.type {
        case XEventKind.expose:
            return surface.handle(&event)
        case XEventKind.buttonPress:
            buttonPressed(&event)
        case XEventKind.motionNotify:
            moved(event.xmotion)
        case XEventKind.buttonRelease where event.xbutton.button == 1:
            released(event.xbutton)
        case XEventKind.keyPress:
            key(KeyStroke(&event))
        case XEventKind.focusIn, XEventKind.focusOut:
            // Grabs (menus, window switching) do not count.
            guard event.xfocus.mode == 0 else { break }
            hasFocus = event.type == XEventKind.focusIn
            if !hasFocus { commitRename() }
            if let focused { invalidate([focused]) }
        case XEventKind.selectionClear, XEventKind.clientMessage where context.isDeleteRequest(event):
            context.stopped = true
        default:
            return false
        }
        return true
    }

    private func handleRoot(_ event: XEvent) -> Bool {
        switch event.type {
        case XEventKind.propertyNotify where event.xproperty.atom == context.atom("_NET_WORKAREA"):
            updateWorkarea()
        case XEventKind.configureNotify where event.xconfigure.window == context.root:
            let width = Int(event.xconfigure.width), height = Int(event.xconfigure.height)
            guard width != surface.width || height != surface.height else { break }
            context.screenResized(width: width, height: height)
            surface.resize(width: width, height: height)
            updateWorkarea()
            loadBackground()
        default:
            return false
        }
        return true
    }

    private func buttonPressed(_ event: inout XEvent) {
        let button = event.xbutton
        let x = Int(button.x), y = Int(button.y)
        pointer = (x, y)
        if let rename, renameRect(rename.id, rename.editor).contains(x: x, y: y) { return }
        commitRename()
        arrival = nil
        XSetInputFocus(context.display, surface.window, 1, button.time)
        let control = button.state & Keys.controlMask != 0
        let hit = item(x: x, y: y)
        switch button.button {
        case 1:
            guard let hit else {
                lastClick = nil
                let base = control ? selected : []
                select(base)
                press = .band(x: x, y: y, base: base)
                return
            }
            if control || button.state & Keys.shiftMask != 0 {
                let was = selected.contains(hit.id)
                select(selected.union([hit.id]))
                press = .item(id: hit.id, x: x, y: y, wasSelected: was)
                lastClick = nil
            } else {
                if !selected.contains(hit.id) { select([hit.id]) }
                press = .item(id: hit.id, x: x, y: y, wasSelected: false)
                if let last = lastClick, last.id == hit.id, button.time &- last.time < 400 {
                    lastClick = nil
                    press = nil
                    select([hit.id])
                    open([hit])
                    return
                }
                lastClick = (hit.id, button.time)
            }
            focused = hit.id
        case 3:
            if hit == nil, control {
                // Ctrl: the window manager's own root menu, which this
                // window would otherwise hide.
                return forwardToRoot(&event)
            }
            if let hit {
                if !selected.contains(hit.id) { select([hit.id]) }
                focused = hit.id
            } else {
                select([])
            }
            openMenu(x: Int(button.x_root), y: Int(button.y_root), on: hit, time: button.time)
        case 2:
            forwardToRoot(&event)
        default:
            break
        }
    }

    private func forwardToRoot(_ event: inout XEvent) {
        // The press grabbed the pointer for this window; the menu needs it.
        XUngrabPointer(context.display, event.xbutton.time)
        event.xbutton.window = context.root
        event.xbutton.subwindow = 0
        event.xbutton.state = 0 // the binding is for the plain button
        XSendEvent(context.display, context.root, 0, XEventMask.buttonPress, &event)
    }

    private func moved(_ motion: XMotionEvent) {
        let x = Int(motion.x), y = Int(motion.y)
        switch press {
        case .item(let id, let startX, let startY, _):
            guard abs(x - startX) > 5 || abs(y - startY) > 5 else { return }
            lastClick = nil
            pointer = (x, y)
            if !items.contains(where: { !$0.isFile && selected.contains($0.id) }) {
                dragStart = cell(x: startX, y: startY)
                press = nil
                let icon = items.first { $0.id == id }?.icon ?? "text-x-generic"
                context.drag.begin(selectedPaths, icon: icon, from: surface.window, rootX: Int(motion.x_root),
                                   rootY: Int(motion.y_root), time: motion.time)
            } else {
                press = .arrange(x: startX, y: startY)
                surface.invalidate()
            }
        case .band(let startX, let startY, let base):
            surface.invalidate(bandRect(startX, startY))
            pointer = (x, y)
            let band = bandRect(startX, startY)
            surface.invalidate(band)
            select(base.union(items.filter { !iconRect(rect($0.id)).intersection(band).isEmpty }.map(\.id)))
        case .arrange:
            pointer = (x, y)
            surface.invalidate()
        case nil:
            break
        }
    }

    private var dragStart: Cell?

    private func released(_ event: XButtonEvent) {
        pointer = (Int(event.x), Int(event.y))
        switch press {
        case .item(let id, _, _, let wasSelected):
            if event.state & (Keys.controlMask | Keys.shiftMask) != 0 {
                if wasSelected { select(selected.subtracting([id])) }
            } else {
                select([id]) // a plain click on one of several icons
            }
        case .band(let x, let y, _):
            surface.invalidate(bandRect(x, y))
        case .arrange(let x, let y):
            press = nil
            moveSelected(from: cell(x: x, y: y), to: cell(x: pointer.x, y: pointer.y))
        case nil:
            break
        }
        press = nil
    }

    private func moveSelected(from: Cell, to: Cell) {
        layout.move(items.map(\.id).filter(selected.contains), columns: to.column - from.column,
                    rows: to.row - from.row)
        saveLayout()
        surface.invalidate()
    }

    // MARK: Keyboard

    private func key(_ key: KeyStroke) {
        if rename != nil { return editName(key) }
        arrival = nil
        switch key.symbol {
        case Keys.returnKey where key.alt: showProperties()
        case Keys.returnKey: open(items.filter { selected.contains($0.id) })
        case Keys.left: step(-1, 0, key)
        case Keys.right: step(1, 0, key)
        case Keys.up: step(0, -1, key)
        case Keys.down: step(0, 1, key)
        case Keys.delete where key.shift: actions.deleteForever(selectedPaths)
        case Keys.delete: actions.moveToTrash(selectedPaths)
        case Keys.f2: if let entry = selectedEntries.first { startRename(entry.path) }
        case Keys.f5: refresh()
        case Keys.escape: select([])
        case Keys.menu, Keys.f10 where key.shift: openKeyboardMenu(key.time)
        case 0x61 where key.control: select(Set(items.map(\.id)))
        case 0x63 where key.control: actions.copy(selectedPaths, cut: false, time: key.time)
        case 0x78 where key.control: actions.copy(selectedPaths, cut: true, time: key.time)
        case 0x76 where key.control: actions.paste(into: directory, time: key.time)
        default: if let text = key.text { find(text, time: key.time) }
        }
    }

    private func step(_ columns: Int, _ rows: Int, _ key: KeyStroke) {
        let next = focused.flatMap { layout.neighbour(of: $0, columns: columns, rows: rows) ?? $0 } ?? items.first?.id
        guard let next else { return }
        focus(next, extending: key.shift)
    }

    private func focus(_ id: String, extending: Bool = false) {
        if let focused { invalidate([focused]) }
        focused = id
        select(extending ? selected.union([id]) : [id])
    }

    /// Typing jumps to the icon whose name starts so.
    private func find(_ text: String, time: Time) {
        typed = (time &- typed.time < 1000 ? typed.text + text : text, time)
        let prefix = typed.text.lowercased()
        if let item = items.first(where: { $0.title.lowercased().hasPrefix(prefix) }) { focus(item.id) }
    }

    // MARK: Renaming

    private func startRename(_ path: String) {
        guard let item = items.first(where: { $0.entry?.path == path }), let entry = item.entry else { return }
        select([item.id])
        focused = item.id
        rename = (item.id, path, TextEditor(fileName: entry.name, isDirectory: entry.isDirectory))
        surface.invalidate()
        XSetInputFocus(context.display, surface.window, 1, 0)
    }

    private func editName(_ key: KeyStroke) {
        guard var current = rename else { return }
        surface.invalidate(renameRect(current.id, current.editor))
        switch current.editor.handle(key) {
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

    private func commitRename() {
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

    private func open(_ items: [Item]) {
        for item in items.prefix(16) {
            switch item.id {
            case Self.homeID: FileActions.launchFileManager(actions.home)
            case Self.trashID: FileActions.launchFileManager(actions.trash.directory)
            default: if let entry = item.entry { actions.open(entry) }
            }
        }
    }

    private func showProperties() {
        if selectedPaths.isEmpty {
            actions.showProperties([selected.contains(Self.homeID) ? actions.home : directory])
        } else {
            actions.showProperties(selectedPaths)
        }
    }

    private func openKeyboardMenu(_ time: Time) {
        let item = items.first { $0.id == focused && selected.contains($0.id) }
        let place = item.map { rect($0.id) } ?? workarea
        openMenu(x: place.x + 50, y: place.y + 40, on: item, time: time)
    }

    private func openMenu(x: Int, y: Int, on item: Item?, time: Time) {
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

    // MARK: Drag and drop

    func dragMoved(rootX: Int, rootY: Int, mode: FileTransfer.Mode, isLocal: Bool) -> FileTransfer.Mode? {
        var target = item(x: rootX, y: rootY)
        if isLocal, let id = target?.id, selected.contains(id) { target = nil } // onto itself
        var result: FileTransfer.Mode? = mode
        if let item = target {
            if item.id == Self.trashID {
                result = .move
            } else if item.id != Self.homeID, item.entry?.isDirectory != true {
                target = nil // a plain file: the drop goes to the desktop
            }
        }
        if target == nil, access(directory, W_OK) != 0 { result = nil }
        highlight(target?.id)
        return result
    }

    func dragLeft() { highlight(nil) }

    private func highlight(_ id: String?) {
        guard id != dropHighlight else { return }
        invalidate([dropHighlight, id].compactMap { $0 })
        dropHighlight = id
    }

    func dropped(_ paths: [String], mode: FileTransfer.Mode, rootX: Int, rootY: Int, isLocal: Bool) {
        let target = item(x: rootX, y: rootY)
        let onSelection = isLocal && target.map { selected.contains($0.id) } == true
        if let target, !onSelection {
            switch target.id {
            case Self.trashID: return actions.moveToTrash(paths)
            case Self.homeID: return actions.transfer(paths, into: actions.home, mode: mode)
            default:
                if let entry = target.entry, entry.isDirectory {
                    return actions.transfer(paths, into: entry.path, mode: mode)
                }
            }
        }
        let cell = cell(x: rootX, y: rootY)
        if isLocal, mode == .move {
            if let dragStart { moveSelected(from: dragStart, to: cell) }
            return
        }
        arrival = cell
        actions.transfer(paths, into: directory, mode: mode)
    }
}

/// The box in which a file name is edited, on the desktop and in views.
enum RenameField {
    static func paint(_ cairo: OpaquePointer, _ editor: TextEditor, in rect: PixelRect) {
        CairoDrawing.fill(cairo, rect, RGBColor(hex: 0xFFFFFF))
        CairoDrawing.setSource(cairo, RGBColor(hex: 0x0A246A))
        cairo_set_line_width(cairo, 1)
        cairo_rectangle(cairo, Double(rect.x) + 0.5, Double(rect.y) + 0.5, Double(rect.width - 1),
                        Double(rect.height - 1))
        cairo_stroke(cairo)
        cairo_save(cairo)
        cairo_rectangle(cairo, Double(rect.x + 3), Double(rect.y + 1), Double(rect.width - 6), Double(rect.height - 2))
        cairo_clip(cairo)
        func advance(_ count: Int) -> Double { TextLayout.width(String(editor.characters[..<count]), size: 11) }
        let room = Double(rect.width - 12)
        let caret = advance(editor.caret)
        // Long names scroll so that the caret stays visible.
        let left = Double(rect.x + 5) - max(0, caret - room)
        let baseline = Double(rect.y + rect.height / 2 + 4)
        CairoDrawing.font(cairo, size: 11)
        CairoDrawing.setSource(cairo, RGBColor(hex: 0x000000))
        CairoDrawing.showText(cairo, editor.text, x: left, y: baseline)
        if editor.selection.isEmpty {
            cairo_rectangle(cairo, (left + caret).rounded(), Double(rect.y + 3), 1, Double(rect.height - 6))
            cairo_fill(cairo)
        } else {
            let start = left + advance(editor.selection.lowerBound), end = left + advance(editor.selection.upperBound)
            cairo_rectangle(cairo, start, Double(rect.y + 3), end - start, Double(rect.height - 6))
            CairoDrawing.setSource(cairo, RGBColor(hex: 0x316AC5))
            cairo_fill_preserve(cairo)
            cairo_clip(cairo)
            CairoDrawing.setSource(cairo, RGBColor(hex: 0xFFFFFF))
            CairoDrawing.showText(cairo, editor.text, x: left, y: baseline)
        }
        cairo_restore(cairo)
    }
}
