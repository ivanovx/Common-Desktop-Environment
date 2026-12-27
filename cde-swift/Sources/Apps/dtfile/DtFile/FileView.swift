import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

struct Button {
    var id: String
    var label: String
    var rect: Rect
}

struct TreeRow {
    var path: String
    var label: String
    var depth: Int
    var current: Bool
    var expanded: Bool
}

/// Един файлов изглед (еквивалент на „file view window“ в dtfile).
final class FileView: XEventTarget, FileDropTarget {
    enum Press {
        case item(index: Int, x: Int, y: Int, wasSelected: Bool)
        /// Избиране с правоъгълник; `base` е избраното преди това (Ctrl).
        case band(x: Int, y: Int, base: Set<String>)
    }

    let context: AppContext
    let actions: FileActions
    let surface: ControlWindow
    let canvas: XCanvas
    private let options: DtFileOptions
    var trash: TrashCan { actions.trash }

    var currentPath: String
    let restrictedRoot: String?
    var filter = FileFilter()
    var sort: SortSpec
    var view: ViewMode
    var entries: [FileEntry] = [] {
        didSet {
            folders = entries.filter { $0.isDirectory && $0.name != ".." }
            shownCount = entries.reduce(0) { $0 + ($1.name == ".." ? 0 : 1) }
        }
    }
    /// Those of `entries` that are in the tree.
    private(set) var folders: [FileEntry] = []
    private(set) var shownCount = 0
    var selected: Set<String> = []
    var anchor: Int?
    var scroll = 0
    var treeScroll = 0
    var status = ""
    var backHistory: [String] = []
    var forwardHistory: [String] = []
    var lastClick: (index: Int, time: Time)?
    var needsRedraw = true
    /// What the window shows.
    var scene = PaintedScene<FileLook>()
    var press: Press?
    var pointer = (x: 0, y: 0)
    var dropHighlight: String?
    var rename: (name: String, editor: TextEditor)?
    var watcher: FolderWatcher?
    private var closing = false
    var activeMenu: String?
    var locationEditing = false
    var location = TextEditor()
    var treeExpanded = true

    // геометрия
    let menuH = 22, toolbarH = 50, pathH = 26, statusH = 22
    let treeRowH = 20
    var width: Int, height: Int
    var buttons: [Button] = []
    var menuButtons: [Button] = []
    var treeButtons: [(rect: Rect, path: String, twisty: Rect?, current: Bool)] = []
    var locationRect = Rect(x: 0, y: 0, width: 0, height: 0)
    var showAllRect = Rect(x: 0, y: 0, width: 0, height: 0)

    let chrome = RGB(0xBEBEBE)
    let area = RGB(0xFFFFFF)
    let selection = RGB(0x316AC5)
    let treeBackground = RGB(0xF5F5F5)

    init?(options: DtFileOptions, startPath: String) {
        self.options = options
        guard let context = AppContext() else {
            FileHandle.standardError.write(Data("dtfile: не мога да отворя X дисплея\n".utf8))
            return nil
        }
        self.context = context
        actions = FileActions(context: context)
        width = options.dirWidth
        height = options.dirHeight
        surface = ControlWindow(
            blitter: context.blitter, parent: context.root, x: 100, y: 100, width: width, height: height,
            eventMask: XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.buttonMotion
                | XEventMask.structureNotify | XEventMask.keyPress | XEventMask.focusChange,
            background: 0xFFFFFF, overrideRedirect: false
        )
        guard surface.isAlive else { return nil }
        canvas = XCanvas(context: context, window: surface.window, width: width, height: height)
        currentPath = (startPath as NSString).standardizingPath
        restrictedRoot = options.restricted ? currentPath : nil
        filter.showHidden = options.showHidden
        sort = SortSpec(order: options.order, direction: options.direction)
        view = options.view
    }

    // MARK: - Цикъл

    func run(exitAfter: Double? = nil) {
        let window = surface.window
        context.describe(window, title: windowTitle, instance: "dtfile", className: "Dtfile")
        context.router.register(window, self)
        context.drag.register(window, self)
        context.beforeWait.append { [unowned self] in if needsRedraw, !closing { redraw() } }
        context.iconsChanged.append { [unowned self] in needsRedraw = true }
        context.clipboard.changed.append { [unowned self] in
            needsRedraw = true
            // Затворен прозорец чака само докато клипбордът е негов.
            if closing, context.clipboard.owned == nil { context.stopped = true }
        }
        actions.report = { [unowned self] in status = $0; needsRedraw = true }
        actions.openFolder = { [unowned self] in navigate(to: $0) }
        actions.changed = { [unowned self] created in
            reload(keepScroll: true, silent: true)
            let names = created.filter { ($0 as NSString).deletingLastPathComponent == currentPath }
                .map { ($0 as NSString).lastPathComponent }
            if !names.isEmpty {
                selected = Set(names)
                if let last = names.last { reveal(last) }
            }
            needsRedraw = true
        }
        watcher = FolderWatcher(context: context) { [unowned self] in reload(keepScroll: true, silent: true) }
        reload()
        surface.show()
        if let exitAfter { context.after(exitAfter) { [unowned self] in context.stopped = true } }
        context.run()
    }

    private var pollTimer: Int?
    var shownTitle: String?

    /// Мрежовите файлови системи не съобщават за чужди промени: само там
    /// папката се препрочита. Иначе в покой няма нито един таймер.
    func pollIfNeeded() {
        context.cancelTimer(pollTimer)
        pollTimer = nil
        guard options.rereadTime > 0, !closing, watcher?.missesChanges(in: currentPath) != false else { return }
        pollTimer = context.after(Double(options.rereadTime)) { [unowned self] in
            pollTimer = nil
            if !closing { reload(keepScroll: true, silent: true) }
        }
    }

    /// Копираното тук трябва да може да се постави и след затварянето:
    /// прозорецът изчезва, а процесът остава, докато клипбордът е негов.
    func close() {
        guard context.clipboard.owned != nil else { context.stopped = true; return }
        closing = true
        XWithdrawWindow(context.display, surface.window, context.screen)
    }

    var windowTitle: String { options.title ?? (currentPath == "/" ? "ROOT" : (currentPath as NSString).lastPathComponent) }

}
