import EDSGeometry
import DesktopModel
import EDSWork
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
    typealias Cell = DesktopLayout.Cell

    struct Item: Equatable {
        /// "/name" for files (no file name contains a slash), otherwise
        /// ":home" or ":trash". Also the key of the saved icon place.
        let id: String
        let title: String
        let icon: String
        let entry: FileEntry?

        var isFile: Bool { entry != nil }
    }

    static let homeID = ":home"
    static let trashID = ":trash"
    static func id(_ name: String) -> String { "/" + name }

    enum Press {
        /// Button 1 went down on an icon.
        case item(id: String, x: Int, y: Int, wasSelected: Bool)
        /// Selecting with a rectangle; `base` was selected before (Ctrl).
        case band(x: Int, y: Int, base: Set<String>)
        /// Home or Trash is among the dragged icons: these only change
        /// their place, they are never handed to another window.
        case arrange(x: Int, y: Int)
    }

    let context: AppContext
    let actions: FileActions
    let surface: ControlWindow
    let directory: String
    let settingsFile: String
    var settings: DesktopSettings
    var layout = DesktopLayout(columns: 1, rows: 1)
    var items: [Item] = []
    var selected = Set<String>()
    var focused: String?
    var press: Press?
    var pointer = (x: 0, y: 0)
    var lastClick: (id: String, time: Time)?
    var dropHighlight: String?
    var rename: (id: String, path: String, editor: TextEditor)?
    var typed = (text: "", time: Time(0))
    /// Where the next new files should appear.
    var arrival: Cell?
    private var watcher: FolderWatcher?

    var background: OpaquePointer?
    var backgroundGeneration = 0
    /// The pages of the wallpaper are in memory since the last pause.
    var hasPainted = false
    var workarea = PixelRect.zero

    static let cellWidth = 100, cellHeight = 92, margin = 8, iconSize = 48

    var dragStart: Cell?

    var hasFocus = false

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

    // MARK: Geometry

    func cell(x: Int, y: Int) -> Cell {
        Cell(column: max(0, (x - workarea.x - Self.margin) / Self.cellWidth),
             row: max(0, (y - workarea.y - Self.margin) / Self.cellHeight))
    }

    func rect(_ id: String) -> PixelRect {
        guard let cell = layout.cells[id] else { return .zero }
        return PixelRect(x: workarea.x + Self.margin + cell.column * Self.cellWidth,
                         y: workarea.y + Self.margin + cell.row * Self.cellHeight,
                         width: Self.cellWidth, height: Self.cellHeight)
    }

    func iconRect(_ rect: PixelRect) -> PixelRect {
        PixelRect(x: rect.x + (rect.width - Self.iconSize) / 2, y: rect.y + 4, width: Self.iconSize,
                  height: Self.iconSize)
    }

    func labelLines(_ title: String) -> [String] {
        TextLayout.wrap(title, width: Self.cellWidth - 8, size: 11, lines: 2)
    }

    func labelRect(_ rect: PixelRect, _ lines: [String]) -> PixelRect {
        let width = Int((lines.map { TextLayout.width($0, size: 11) }.max() ?? 0).rounded(.up)) + 8
        return PixelRect(x: rect.x + (rect.width - width) / 2, y: rect.y + 56, width: width, height: lines.count * 15 + 3)
    }

    /// The icon or its label is hit, not the empty corners of its cell.
    func item(x: Int, y: Int) -> Item? {
        items.first { item in
            let cell = rect(item.id)
            guard cell.contains(x: x, y: y) else { return false }
            return iconRect(cell).insetBy(-4, -4).contains(x: x, y: y)
                || labelRect(cell, labelLines(item.title)).contains(x: x, y: y)
        }
    }

    func invalidate(_ ids: any Sequence<String>) {
        for id in ids { surface.invalidate(rect(id)) }
    }

    func select(_ new: Set<String>) {
        guard new != selected else { return }
        invalidate(new.symmetricDifference(selected))
        selected = new
    }

    var selectedEntries: [FileEntry] { items.filter { selected.contains($0.id) }.compactMap(\.entry) }
    var selectedPaths: [String] { selectedEntries.map(\.path) }

}
