import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

private struct Button {
    var id: String
    var label: String
    var rect: Rect
}

private struct TreeRow {
    var path: String
    var label: String
    var depth: Int
    var current: Bool
    var expanded: Bool
}

/// Един файлов изглед (еквивалент на „file view window“ в dtfile).
final class FileView: XEventTarget, FileDropTarget {
    private enum Press {
        case item(index: Int, x: Int, y: Int, wasSelected: Bool)
        /// Избиране с правоъгълник; `base` е избраното преди това (Ctrl).
        case band(x: Int, y: Int, base: Set<String>)
    }

    private let context: AppContext
    private let actions: FileActions
    private let surface: ControlWindow
    private let canvas: XCanvas
    private let options: DtFileOptions
    private var trash: TrashCan { actions.trash }

    private(set) var currentPath: String
    private let restrictedRoot: String?
    private var filter = FileFilter()
    private var sort: SortSpec
    private var view: ViewMode
    private var entries: [FileEntry] = []
    private var selected: Set<String> = []
    private var anchor: Int?
    private var scroll = 0
    private var treeScroll = 0
    private var status = ""
    private var backHistory: [String] = []
    private var forwardHistory: [String] = []
    private var lastClick: (index: Int, time: Time)?
    private var needsRedraw = true
    private var press: Press?
    private var pointer = (x: 0, y: 0)
    private var dropHighlight: String?
    private var rename: (name: String, editor: TextEditor)?
    private var watcher: FolderWatcher?
    private var closing = false
    private var activeMenu: String?
    private var locationEditing = false
    private var location = TextEditor()
    private var treeExpanded = true

    // геометрия
    private let menuH = 22, toolbarH = 50, pathH = 26, statusH = 22
    private let treeRowH = 20
    private var width: Int, height: Int
    private var buttons: [Button] = []
    private var menuButtons: [Button] = []
    private var treeButtons: [(rect: Rect, path: String, twisty: Rect?, current: Bool)] = []
    private var locationRect = Rect(x: 0, y: 0, width: 0, height: 0)
    private var showAllRect = Rect(x: 0, y: 0, width: 0, height: 0)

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
    private var shownTitle: String?

    /// Мрежовите файлови системи не съобщават за чужди промени: само там
    /// папката се препрочита. Иначе в покой няма нито един таймер.
    private func pollIfNeeded() {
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
    private func close() {
        guard context.clipboard.owned != nil else { context.stopped = true; return }
        closing = true
        XWithdrawWindow(context.display, surface.window, context.screen)
    }

    var windowTitle: String { options.title ?? (currentPath == "/" ? "ROOT" : (currentPath as NSString).lastPathComponent) }

    // MARK: - Данни

    func reload(keepScroll: Bool = false, silent: Bool = false) {
        do {
            let new = try DirectoryListing.read(currentPath, filter: filter, sort: sort, restrictedRoot: restrictedRoot)
            if new != entries { entries = new; needsRedraw = true }
            selected = selected.filter { n in entries.contains { $0.name == n } }
            if !keepScroll { scroll = 0 }
            if !silent { status = "" }
        } catch {
            status = "\(error)"
            needsRedraw = true
        }
        if let current = rename, !entries.contains(where: { $0.name == current.name }) { rename = nil }
        // Всяка смяна на заглавието буди window manager-а.
        if shownTitle != windowTitle {
            shownTitle = windowTitle
            context.setTitle(surface.window, windowTitle)
        }
        watcher?.watch([currentPath])
        pollIfNeeded()
        clampScroll()
    }

    func navigate(to path: String, recordHistory: Bool = true) {
        let expandedPath = path.hasPrefix("~/")
            ? ((ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) as NSString).appendingPathComponent(String(path.dropFirst(2)))
            : path
        var isDir: ObjCBool = false
        let p = (expandedPath as NSString).standardizingPath
        guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue else {
            status = "\(p): not a directory"; needsRedraw = true; return
        }
        if let r = restrictedRoot, !(p == r || p.hasPrefix(r + "/")) {
            status = "Access outside \(r) is restricted"; needsRedraw = true; return
        }
        guard access(p, R_OK) == 0 else { status = "\(p): permission denied"; needsRedraw = true; return }
        if p != currentPath, recordHistory {
            backHistory.append(currentPath)
            forwardHistory = []
        }
        currentPath = p
        locationEditing = false
        rename = nil
        treeScroll = 0
        selected = []; anchor = nil
        reload()
    }

    private func goUp() {
        if let p = IconicPath.parent(of: currentPath, restrictedRoot: restrictedRoot) { navigate(to: p) }
    }

    private func goBack() {
        guard let path = backHistory.last else { return }
        let previous = currentPath
        navigate(to: path, recordHistory: false)
        if currentPath != previous {
            backHistory.removeLast()
            forwardHistory.append(previous)
        }
    }

    private func goForward() {
        guard let path = forwardHistory.last else { return }
        let previous = currentPath
        navigate(to: path, recordHistory: false)
        if currentPath != previous {
            forwardHistory.removeLast()
            backHistory.append(previous)
        }
    }

    private func open(_ e: FileEntry) {
        if e.isDirectory { navigate(to: e.name == ".." ? (currentPath as NSString).deletingLastPathComponent
                                    .isEmpty ? "/" : (currentPath as NSString).deletingLastPathComponent : e.path) ; return }
        actions.open(e)
        needsRedraw = true
    }

    private var selectedEntries: [FileEntry] { entries.filter { selected.contains($0.name) && $0.name != ".." } }
    private var inTrash: Bool { currentPath == trash.directory || currentPath.hasPrefix(trash.directory + "/") }

    // MARK: - Действия

    private func perform(_ id: String, time: Time = 0) {
        switch id {
        case "back": goBack()
        case "forward": goForward()
        case "up": goUp()
        case "home": navigate(to: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
        case "hidden": filter.showHidden.toggle(); reload(keepScroll: true)
        case "view": view = view.next; clampScroll()
        case "view-icon": view = .largeIcon; clampScroll()
        case "view-brief": view = .smallIcon; clampScroll()
        case "view-detailed": view = .attributes; clampScroll()
        case "view-custom": view = .noIcon; clampScroll()
        case "order": sort.order = sort.order.next; reload(keepScroll: true)
        case "dir": sort.direction = sort.direction == .ascending ? .descending : .ascending; reload(keepScroll: true)
        case "sort-name": sort.order = .alphabetical; reload(keepScroll: true)
        case "sort-type": sort.order = .fileType; reload(keepScroll: true)
        case "sort-date": sort.order = .date; reload(keepScroll: true)
        case "sort-size": sort.order = .size; reload(keepScroll: true)
        case "trash": navigate(to: trash.directory)
        case "mkdir": actions.newFolder(in: currentPath).map(startRename)
        case "mkfile": actions.newFile(in: currentPath).map(startRename)
        case "reread": reload(keepScroll: true)
        case "delete": if inTrash { actions.deleteForever(selectedPaths) } else { actions.moveToTrash(selectedPaths) }
        case "restore": actions.restore(selectedPaths)
        case "empty": actions.emptyTrash()
        case "open": selectedEntries.prefix(16).forEach(open)
        case "rename": if let entry = selectedEntries.first { startRename(entry.path) }
        case "properties": actions.showProperties(selectedPaths.isEmpty ? [currentPath] : selectedPaths)
        case "terminal": actions.openTerminal(in: currentPath)
        case "background": actions.chooseBackground()
        case "copy": actions.copy(selectedPaths, cut: false, time: time)
        case "cut": actions.copy(selectedPaths, cut: true, time: time)
        case "paste": actions.paste(into: currentPath, time: time)
        case "select-all": selected = Set(entries.filter { $0.name != ".." }.map(\.name))
        case "quit": close()
        case "about": status = "dtfile - CDE file manager"
        default: break
        }
        needsRedraw = true
    }

    private var selectedPaths: [String] { selectedEntries.map(\.path) }

    private func startRename(_ path: String) {
        guard let index = entries.firstIndex(where: { $0.path == path && $0.name != ".." }) else { return }
        selected = [entries[index].name]
        anchor = index
        reveal(entries[index].name)
        rename = (entries[index].name, TextEditor(fileName: entries[index].name, isDirectory: entries[index].isDirectory))
        needsRedraw = true
    }

    private func commitRename() {
        guard let current = rename else { return }
        rename = nil
        needsRedraw = true
        let name = current.editor.text
        guard !name.isEmpty, name != current.name else { return }
        _ = actions.rename((currentPath as NSString).appendingPathComponent(current.name), to: name)
    }

    /// Превърта така, че елементът да се вижда.
    private func reveal(_ name: String) {
        guard let index = entries.firstIndex(where: { $0.name == name }) else { return }
        let rect = itemRect(index)
        if rect.y < contentRect.y { scroll -= contentRect.y - rect.y }
        if rect.maxY > contentRect.maxY { scroll += rect.maxY - contentRect.maxY }
        clampScroll()
        needsRedraw = true
    }

    // MARK: - Събития

    func handle(_ ev: inout XEvent) -> Bool {
        switch ev.type {
        case XEventKind.expose:
            let e = ev.xexpose
            if !needsRedraw { canvas.present(PixelRect(x: Int(e.x), y: Int(e.y), width: Int(e.width), height: Int(e.height))) }
        case XEventKind.configureNotify:
            let w = Int(ev.xconfigure.width), h = Int(ev.xconfigure.height)
            if w != width || h != height {
                width = w; height = h
                surface.sizeChanged(width: w, height: h)
                canvas.resizeBuffer(width: w, height: h)
                clampScroll(); needsRedraw = true
            }
        case XEventKind.clientMessage where context.isDeleteRequest(ev):
            close()
        case XEventKind.buttonPress:
            onClick(ev.xbutton)
        case XEventKind.motionNotify:
            onMotion(ev.xmotion)
        case XEventKind.buttonRelease where ev.xbutton.button == 1:
            onRelease(ev.xbutton)
        case XEventKind.keyPress:
            onKey(&ev)
        case XEventKind.focusOut where ev.xfocus.mode == 0:
            commitRename()
        default:
            return false
        }
        return true
    }

    private func onClick(_ e: XButtonEvent) {
        let x = Int(e.x), y = Int(e.y)
        pointer = (x, y)
        if e.button == 4 || e.button == 5 {
            let delta = e.button == 4 ? -40 : 40
            if contentRect.contains(x, y), x < treeWidth {
                treeScroll = max(0, treeScroll + delta)
            } else {
                scroll += delta
                clampScroll()
            }
            needsRedraw = true
            return
        }
        if let rename, renameRect(rename.name, rename.editor)?.contains(x, y) == true { return }
        commitRename()
        if locationEditing, !locationRect.contains(x, y) { locationEditing = false; needsRedraw = true }
        if e.button == 3 { return openContextMenu(e) }
        guard e.button == 1 else { return }

        if let menu = menuButtons.first(where: { $0.rect.contains(x, y) }) {
            openMenu(menu, rootX: Int(e.x_root) - x, rootY: Int(e.y_root) - y, time: e.time)
            return
        }
        if let b = buttons.first(where: { $0.rect.contains(x, y) }) { perform(b.id, time: e.time); return }
        if locationRect.contains(x, y) {
            if !locationEditing {
                location = TextEditor(currentPath)
                location.selectAll()
                locationEditing = true
            }
            needsRedraw = true
            return
        }
        if showAllRect.contains(x, y) {
            perform("hidden")
            return
        }
        if let row = treeButtons.first(where: { $0.rect.contains(x, y) }) {
            if let twisty = row.twisty, twisty.contains(x, y), row.current {
                treeExpanded.toggle()
                needsRedraw = true
            } else {
                navigate(to: row.path)
            }
            return
        }

        let control = e.state & Keys.controlMask != 0
        guard let idx = itemIndex(atX: x, y: y) else {
            lastClick = nil
            if filePaneRect.contains(x, y) {
                if !control { selected = []; anchor = nil }
                press = .band(x: x, y: y, base: selected)
                needsRedraw = true
            }
            return
        }
        let entry = entries[idx]
        let was = selected.contains(entry.name)
        if control {
            selected.insert(entry.name)
            press = .item(index: idx, x: x, y: y, wasSelected: was)
            lastClick = nil
        } else if e.state & Keys.shiftMask != 0, let a = anchor, entries.indices.contains(a) {
            for i in min(a, idx)...max(a, idx) { selected.insert(entries[i].name) }
            lastClick = nil
            needsRedraw = true
            return
        } else {
            if !was { selected = [entry.name] }
            if let last = lastClick, last.index == idx, e.time &- last.time < 400 {
                lastClick = nil
                press = nil
                selected = [entry.name]
                open(entry)
                return
            }
            lastClick = (idx, e.time)
            press = .item(index: idx, x: x, y: y, wasSelected: false)
        }
        anchor = idx
        needsRedraw = true
    }

    private func onMotion(_ e: XMotionEvent) {
        let x = Int(e.x), y = Int(e.y)
        switch press {
        case .item(let index, let startX, let startY, _):
            guard abs(x - startX) > 5 || abs(y - startY) > 5 else { return }
            press = nil
            lastClick = nil
            guard entries.indices.contains(index), !selectedPaths.isEmpty else { return }
            context.drag.begin(selectedPaths, icon: FileIcon.key(for: entries[index], home: actions.home),
                               from: surface.window, rootX: Int(e.x_root), rootY: Int(e.y_root), time: e.time)
        case .band(let startX, let startY, let base):
            pointer = (x, y)
            let band = bandRect(startX, startY)
            selected = base.union(entries.indices.filter { itemRect($0).intersects(band) && entries[$0].name != ".." }
                .map { entries[$0].name })
            needsRedraw = true
        case nil:
            break
        }
    }

    private func onRelease(_ e: XButtonEvent) {
        if case .item(let index, _, _, let wasSelected) = press, entries.indices.contains(index) {
            let name = entries[index].name
            if e.state & Keys.controlMask == 0 { selected = [name] } else if wasSelected { selected.remove(name) }
        }
        press = nil
        needsRedraw = true
    }

    private func bandRect(_ x: Int, _ y: Int) -> Rect {
        Rect(x: min(x, pointer.x), y: min(y, pointer.y), width: abs(x - pointer.x) + 1, height: abs(y - pointer.y) + 1)
    }

    // MARK: - Менюта

    private func openContextMenu(_ e: XButtonEvent) {
        let x = Int(e.x), y = Int(e.y), time = e.time
        var menu: [MenuItem]
        if let row = treeButtons.first(where: { $0.rect.contains(x, y) }) {
            guard let entry = FileClassifier.entry(atPath: row.path) else { return }
            menu = actions.menu(for: [entry], time: time) { [unowned self] in startRename($0.path) }
            // Преименуване и кошче само за това, което се вижда в изгледа.
            if !entries.contains(where: { $0.path == row.path && $0.name != ".." }) {
                menu.removeAll { ["Rename", "Move to Trash", "Cut"].contains($0.label) }
            }
        } else if let index = itemIndex(atX: x, y: y), entries[index].name != ".." {
            if !selected.contains(entries[index].name) { selected = [entries[index].name]; anchor = index }
            menu = actions.menu(for: selectedEntries, time: time) { [unowned self] in startRename($0.path) }
        } else if filePaneRect.contains(x, y) {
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

    private func backgroundMenu(_ time: Time) -> [MenuItem] {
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

    private func openMenu(_ button: Button, rootX: Int, rootY: Int, time: Time) {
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

    // MARK: - Влачене и пускане

    func dragMoved(rootX: Int, rootY: Int, mode: FileTransfer.Mode, isLocal: Bool) -> FileTransfer.Mode? {
        let target = dropFolder(rootX, rootY, isLocal: isLocal)
        if target?.name != dropHighlight { dropHighlight = target?.name; needsRedraw = true }
        guard let target, access(target.path, W_OK) == 0 else { return nil }
        // В кошчето влиза само с преместване, а местене на същото място е безсмислено.
        if target.path == trash.directory { return inTrash && isLocal ? nil : .move }
        return isLocal && target.path == currentPath && mode == .move ? nil : mode
    }

    func dragLeft() { dropHighlight = nil; needsRedraw = true }

    func dropped(_ paths: [String], mode: FileTransfer.Mode, rootX: Int, rootY: Int, isLocal: Bool) {
        guard let target = dropFolder(rootX, rootY, isLocal: isLocal) else { return }
        if target.path == trash.directory { return actions.moveToTrash(paths) }
        actions.transfer(paths, into: target.path, mode: mode)
    }

    /// Папката под показалеца: елемент, ред от дървото или текущата.
    private func dropFolder(_ rootX: Int, _ rootY: Int, isLocal: Bool) -> (path: String, name: String?)? {
        guard let (x, y, _) = DisplayScale.translate(context.display, from: context.root, to: surface.window, x: rootX, y: rootY) else {
            return nil
        }
        if let row = treeButtons.first(where: { $0.rect.contains(x, y) }) { return (row.path, nil) }
        guard filePaneRect.contains(x, y) else { return nil }
        if let index = itemIndex(atX: x, y: y), entries[index].isDirectory,
           !(isLocal && selected.contains(entries[index].name)) {
            return (entries[index].path, entries[index].name)
        }
        return (currentPath, nil)
    }

    private func onKey(_ ev: inout XEvent) {
        let key = KeyStroke(&ev)
        defer { needsRedraw = true }
        if locationEditing {
            switch location.handle(key) {
            case .editing: break
            case .commit:
                locationEditing = false
                navigate(to: location.text)
            case .cancel: locationEditing = false
            }
            return
        }
        if var current = rename {
            switch current.editor.handle(key) {
            case .editing: rename = current
            case .commit: commitRename()
            case .cancel: rename = nil
            }
            return
        }
        switch key.symbol {
        case Keys.backSpace: goUp()
        case Keys.returnKey where key.alt: perform("properties")
        case Keys.returnKey:
            if let entry = selectedEntries.first ?? entries.first(where: { selected.contains($0.name) }) { open(entry) }
        case Keys.delete where key.shift: actions.deleteForever(selectedPaths)
        case Keys.delete: perform("delete")
        case Keys.f2: perform("rename")
        case Keys.f5: perform("reread")
        case Keys.escape: selected = []
        case Keys.left: step(-1, key)
        case Keys.right: step(1, key)
        case Keys.up: step(-columns, key)
        case Keys.down: step(columns, key)
        case Keys.home: step(-entries.count, key)
        case Keys.end: step(entries.count, key)
        case Keys.pageUp: scroll -= contentRect.height; clampScroll()
        case Keys.pageDown: scroll += contentRect.height; clampScroll()
        case Keys.menu, Keys.f10 where key.shift: openKeyboardMenu(key.time)
        case 0x62 where key.control: goBack()
        case 0x66 where key.control: goForward()
        case 0x68 where key.control: perform("hidden")
        case 0x6C where key.control:
            location = TextEditor(currentPath)
            location.selectAll()
            locationEditing = true
        case 0x77 where key.control: close()
        case 0x61 where key.control: perform("select-all")
        case 0x63 where key.control: perform("copy", time: key.time)
        case 0x78 where key.control: perform("cut", time: key.time)
        case 0x76 where key.control: perform("paste", time: key.time)
        default: break
        }
    }

    private func step(_ distance: Int, _ key: KeyStroke) {
        guard !entries.isEmpty else { return }
        let index = anchor.map { max(0, min(entries.count - 1, $0 + distance)) } ?? 0
        anchor = index
        if key.shift { selected.insert(entries[index].name) } else { selected = [entries[index].name] }
        reveal(entries[index].name)
    }

    private func openKeyboardMenu(_ time: Time) {
        let index = anchor.flatMap { entries.indices.contains($0) && selected.contains(entries[$0].name) ? $0 : nil }
        let place = index.map(itemRect) ?? filePaneRect
        let point = DisplayScale.translate(context.display, from: surface.window, to: context.root, x: place.x + 30, y: place.y + 16)
        let menu = selectedEntries.isEmpty ? backgroundMenu(time)
            : actions.menu(for: selectedEntries, time: time) { [unowned self] in startRename($0.path) }
        context.openMenu(menu, x: point?.x ?? 0, y: point?.y ?? 0, time: time)
    }

    // MARK: - Разположение на елементите

    private var contentRect: Rect {
        Rect(x: 0, y: menuH + toolbarH + pathH, width: width,
             height: max(1, height - menuH - toolbarH - pathH - statusH))
    }

    private var treeWidth: Int { max(0, min(width - 1, min(220, max(130, width / 4)))) }

    private var filePaneRect: Rect {
        let x = min(width, treeWidth + 4)
        return Rect(x: x, y: contentRect.y, width: max(1, width - x), height: contentRect.height)
    }

    private var cell: (w: Int, h: Int) {
        switch view {
        case .largeIcon: return (100, 88)
        case .smallIcon: return (176, 22)
        case .noIcon: return (150, 18)
        case .attributes: return (max(filePaneRect.width - 16, 100), 20)
        }
    }

    private var columns: Int { max(1, (filePaneRect.width - 16) / cell.w) }
    private var contentHeight: Int { ((entries.count + columns - 1) / columns) * cell.h + 8 }

    private func clampScroll() {
        scroll = max(0, min(scroll, max(0, contentHeight - contentRect.height)))
    }

    private func itemRect(_ i: Int) -> Rect {
        let c = cell, col = i % columns, row = i / columns
        return Rect(x: filePaneRect.x + 5 + col * c.w, y: contentRect.y + 4 + row * c.h - scroll, width: c.w, height: c.h)
    }

    private func itemIndex(atX x: Int, y: Int) -> Int? {
        guard filePaneRect.contains(x, y) else { return nil }
        for i in entries.indices { let r = itemRect(i); if r.contains(x, y) { return i } }
        return nil
    }

    // MARK: - Рисуване

    private let chrome = RGB(0xBEBEBE)
    private let area = RGB(0xFFFFFF)
    private let selection = RGB(0x316AC5)
    private let treeBackground = RGB(0xF5F5F5)

    private func redraw() {
        needsRedraw = false
        canvas.begin()
        canvas.fill(Rect(x: 0, y: 0, width: width, height: height), area)

        // The file pane is kept white while the surrounding controls use classic gray chrome.
        canvas.clipped(filePaneRect) {
            for i in entries.indices {
                let r = itemRect(i)
                if r.maxY < contentRect.y || r.y > contentRect.maxY { continue }
                drawItem(entries[i], r)
            }
            if case .band(let x, let y, _) = press { canvas.band(bandRect(x, y), selection) }
            if let rename, let r = renameRect(rename.name, rename.editor), let cairo = canvas.cairo {
                RenameField.paint(cairo, rename.editor, in: PixelRect(x: r.x, y: r.y, width: r.width, height: r.height))
            }
        }
        drawTree()
        drawScrollbar()
        drawMenuBar()
        drawToolbar()
        drawPathBar()
        drawStatus()
        canvas.present()
    }

    private func fit(_ s: String, _ maxW: Int) -> String { TextLayout.fit(s, width: maxW, size: XCanvas.fontSize) }

    private func renameRect(_ name: String, _ editor: TextEditor) -> Rect? {
        guard let index = entries.firstIndex(where: { $0.name == name }) else { return nil }
        let r = itemRect(index)
        let wanted = Int(TextLayout.width(editor.text, size: 11)) + 18
        if view == .largeIcon {
            let w = min(filePaneRect.width - 4, min(260, max(r.width - 6, wanted)))
            let x = max(filePaneRect.x + 2, min(filePaneRect.maxX - w - 2, r.x + (r.width - w) / 2))
            return Rect(x: x, y: r.y + 55, width: w, height: 21)
        }
        let x = r.x + (view == .noIcon ? 0 : 20)
        return Rect(x: x, y: r.y - 1, width: min(max(filePaneRect.maxX - x - 12, 40), max(150, wanted)), height: r.height)
    }

    private func drawItem(_ e: FileEntry, _ r: Rect) {
        let isSel = selected.contains(e.name)
        let opacity = context.clipboard.isCut(e.path) && e.name != ".." ? 0.45 : 1
        let white = RGB(0xFFFFFF)
        let key = e.name == ".." ? "go-up|folder" : FileIcon.key(for: e, home: actions.home)
        switch view {
        case .largeIcon:
            if dropHighlight == e.name { canvas.band(Rect(x: r.x + 2, y: r.y + 1, width: r.width - 4, height: r.height - 2), selection) }
            canvas.icon(key, x: r.x + (r.width - 48) / 2, y: r.y + 4, size: 48, opacity: opacity)
            if e.isSymlink { linkMark(x: r.x + (r.width - 48) / 2, y: r.y + 40) }
            if rename?.name == e.name { return }
            let lines = TextLayout.wrap(e.name, width: r.width - 8, size: XCanvas.fontSize, lines: 2)
            if isSel {
                let w = (lines.map(canvas.textWidth).max() ?? 0) + 8
                canvas.fill(Rect(x: r.x + (r.width - w) / 2, y: r.y + 55, width: w, height: lines.count * 14 + 3), selection)
            }
            for (i, line) in lines.enumerated() {
                canvas.centeredText(line, in: Rect(x: r.x, y: r.y + 56 + i * 14, width: r.width, height: 14),
                                    isSel ? white : Palette.text)
            }
        case .smallIcon, .noIcon, .attributes:
            if isSel { canvas.fill(Rect(x: r.x, y: r.y, width: r.width - 2, height: r.height - 1), selection) }
            if dropHighlight == e.name { canvas.band(Rect(x: r.x, y: r.y, width: r.width - 2, height: r.height - 1), selection) }
            var tx = r.x + 4
            if view != .noIcon {
                canvas.icon(key, x: r.x + 3, y: r.y + (r.height - 16) / 2, size: 16, opacity: opacity)
                if e.isSymlink { linkMark(x: r.x + 3, y: r.y + r.height - 9) }
                tx = r.x + 24
            }
            if rename?.name == e.name { return }
            let text = view == .attributes ? AttributeFormatter.line(e) : e.name
            canvas.text(fit(text, r.width - (tx - r.x) - 6), x: tx, baseline: r.y + r.height / 2 + 4,
                        isSel ? white : Palette.text)
        }
    }

    private func linkMark(x: Int, y: Int) {
        canvas.triangle([(x, y + 8), (x + 8, y + 8), (x, y)], RGB(0x2040A0))
    }

    private func drawScrollbar() {
        let total = contentHeight, vis = contentRect.height
        guard total > vis else { return }
        let track = Rect(x: width - 10, y: contentRect.y, width: 10, height: vis)
        canvas.fill(track, chrome.darker.scaled(1.3))
        let th = max(16, vis * vis / total)
        let ty = track.y + (vis - th) * scroll / max(1, total - vis)
        canvas.fill(Rect(x: track.x, y: ty, width: 10, height: th), chrome)
        canvas.bevel(Rect(x: track.x, y: ty, width: 10, height: th), base: chrome, raised: true, thickness: 1)
    }

    private func drawMenuBar() {
        canvas.fill(Rect(x: 0, y: 0, width: width, height: menuH), chrome)
        menuButtons = []
        var x = 4
        for (id, label) in [("file", "File"), ("edit", "Edit"), ("layout", "Layout"),
                            ("commands", "Commands"), ("help", "Help")] {
            let rect = Rect(x: x, y: 1, width: canvas.textWidth(label) + 18, height: menuH - 2)
            if activeMenu == id {
                canvas.fill(rect, chrome)
                canvas.bevel(rect, base: chrome, raised: false, thickness: 1)
            }
            canvas.centeredText(label, in: rect, Palette.text)
            menuButtons.append(Button(id: id, label: label, rect: rect))
            x = rect.maxX + 2
        }
        canvas.line(0, menuH - 1, width, menuH - 1, chrome.darker)
    }

    private func drawToolbar() {
        let barY = menuH
        canvas.fill(Rect(x: 0, y: barY, width: width, height: toolbarH), chrome)
        let items = [("back", "Back"), ("up", "Up"), ("forward", "Forward"),
                     ("reread", "Rescan"), ("home", "Home"), ("view-icon", "Icon"),
                     ("view-brief", "Brief"), ("view-detailed", "Detailed"), ("view-custom", "Custom")]
        buttons = []
        var x = 3
        for (id, label) in items where x < width {
            let r = Rect(x: x, y: barY + 2, width: min(58, width - x), height: toolbarH - 4)
            let isSelectedView = (id == "view-icon" && view == .largeIcon)
                || (id == "view-brief" && view == .smallIcon)
                || (id == "view-detailed" && view == .attributes)
                || (id == "view-custom" && view == .noIcon)
            canvas.fill(r, chrome)
            canvas.bevel(r, base: chrome, raised: !isSelectedView, thickness: 1)
            drawToolbarIcon(id, centerX: r.x + r.width / 2, y: r.y + 3)
            canvas.centeredText(label, in: Rect(x: r.x, y: r.maxY - 16, width: r.width, height: 13), Palette.text)
            buttons.append(Button(id: id, label: label, rect: r))
            x += r.width + 2
        }
        canvas.line(0, barY + toolbarH - 1, width, barY + toolbarH - 1, chrome.darker)
    }

    private func drawToolbarIcon(_ id: String, centerX cx: Int, y: Int) {
        let ink = RGB(0x303030)
        switch id {
        case "back":
            canvas.triangle([(cx - 7, y + 9), (cx + 1, y + 3), (cx + 1, y + 15)], ink)
            canvas.line(cx, y + 9, cx + 7, y + 9, ink)
        case "up":
            canvas.triangle([(cx, y + 3), (cx - 7, y + 11), (cx + 7, y + 11)], ink)
            canvas.line(cx, y + 10, cx, y + 16, ink)
        case "forward":
            canvas.triangle([(cx + 7, y + 9), (cx - 1, y + 3), (cx - 1, y + 15)], ink)
            canvas.line(cx - 7, y + 9, cx, y + 9, ink)
        case "reread":
            canvas.line(cx - 6, y + 6, cx + 3, y + 4, ink)
            canvas.line(cx + 3, y + 4, cx + 7, y + 9, ink)
            canvas.line(cx + 7, y + 9, cx + 5, y + 14, ink)
            canvas.line(cx + 5, y + 14, cx - 3, y + 15, ink)
            canvas.triangle([(cx + 7, y + 9), (cx + 2, y + 7), (cx + 3, y + 12)], ink)
        case "home":
            canvas.line(cx - 8, y + 10, cx, y + 3, ink)
            canvas.line(cx, y + 3, cx + 8, y + 10, ink)
            canvas.line(cx - 6, y + 9, cx - 6, y + 16, ink)
            canvas.line(cx + 6, y + 9, cx + 6, y + 16, ink)
            canvas.line(cx - 6, y + 16, cx + 6, y + 16, ink)
            canvas.fill(Rect(x: cx - 2, y: y + 11, width: 4, height: 5), ink)
        case "view-icon":
            for dx in [-5, 2] { for dy in [5, 12] { canvas.fill(Rect(x: cx + dx, y: y + dy, width: 5, height: 5), ink) } }
        case "view-brief":
            for dy in [5, 10, 15] {
                canvas.fill(Rect(x: cx - 7, y: y + dy, width: 3, height: 3), ink)
                canvas.line(cx - 2, y + dy + 1, cx + 7, y + dy + 1, ink)
            }
        case "view-detailed":
            canvas.bevel(Rect(x: cx - 8, y: y + 4, width: 16, height: 13), base: RGB(0xF5F5F5), raised: true, thickness: 1)
            canvas.line(cx - 7, y + 8, cx + 7, y + 8, ink)
            canvas.line(cx - 7, y + 12, cx + 7, y + 12, ink)
            canvas.line(cx - 2, y + 5, cx - 2, y + 16, ink)
        default:
            canvas.bevel(Rect(x: cx - 7, y: y + 4, width: 14, height: 13), base: RGB(0xF5F5F5), raised: true, thickness: 1)
            canvas.line(cx - 4, y + 13, cx + 4, y + 6, ink)
            canvas.line(cx - 4, y + 13, cx + 1, y + 16, ink)
        }
    }

    private func drawTree() {
        let pane = Rect(x: 0, y: contentRect.y, width: treeWidth, height: contentRect.height)
        canvas.fill(pane, treeBackground)
        treeButtons = []
        let components = IconicPath.components(of: currentPath, restrictedRoot: restrictedRoot)
        var rows = components.enumerated().map { index, component in
            TreeRow(path: component.path, label: component.label, depth: index,
                    current: index == components.count - 1,
                    expanded: index < components.count - 1 || treeExpanded)
        }
        if treeExpanded {
            rows += entries.filter { $0.isDirectory && $0.name != ".." }.map {
                TreeRow(path: $0.path, label: $0.name, depth: components.count, current: false, expanded: false)
            }
        }
        treeScroll = max(0, min(treeScroll, max(0, rows.count * treeRowH - pane.height)))
        for (index, row) in rows.enumerated() {
            let rect = Rect(x: 0, y: pane.y + index * treeRowH - treeScroll, width: pane.width, height: treeRowH)
            guard rect.maxY > pane.y, rect.y < pane.maxY else { continue }
            if row.current { canvas.fill(rect, selection) }
            let twisty = Rect(x: 3 + row.depth * 12, y: rect.y + 4, width: 12, height: 12)
            if row.expanded {
                canvas.triangle([(twisty.x + 2, twisty.y + 3), (twisty.x + 10, twisty.y + 3), (twisty.x + 6, twisty.y + 9)],
                               row.current ? RGB(0xFFFFFF) : RGB(0x303030))
            } else {
                canvas.triangle([(twisty.x + 3, twisty.y + 2), (twisty.x + 3, twisty.y + 10), (twisty.x + 9, twisty.y + 6)],
                               row.current ? RGB(0xFFFFFF) : RGB(0x303030))
            }
            let labelX = twisty.maxX + 2
            canvas.text(fit(row.label, max(0, pane.width - labelX - 4)), x: labelX, baseline: rect.y + 14,
                        row.current ? RGB(0xFFFFFF) : Palette.text)
            treeButtons.append((rect, row.path, twisty, row.current))
        }
        canvas.line(pane.maxX, pane.y, pane.maxX, pane.maxY, chrome.darker)
        canvas.line(pane.maxX + 1, pane.y, pane.maxX + 1, pane.maxY, chrome.lighter)
    }

    private func drawPathBar() {
        let barY = menuH + toolbarH
        let bar = Rect(x: 0, y: barY, width: width, height: pathH)
        canvas.fill(bar, chrome)
        canvas.text("Location:", x: 7, baseline: barY + 18, Palette.text)
        locationRect = Rect(x: 70, y: barY + 3, width: max(1, width - 76), height: pathH - 6)
        canvas.fill(locationRect, RGB(0xFFFFFF))
        canvas.bevel(locationRect, base: RGB(0xFFFFFF), raised: false, thickness: 1)
        if locationEditing, let cairo = canvas.cairo {
            RenameField.paint(cairo, location, in: PixelRect(x: locationRect.x, y: locationRect.y,
                                                             width: locationRect.width, height: locationRect.height))
        } else {
            canvas.text(fit(currentPath, locationRect.width - 10), x: locationRect.x + 5, baseline: locationRect.y + 14,
                        Palette.text)
        }
        canvas.line(0, bar.maxY - 1, width, bar.maxY - 1, chrome.darker)
    }

    private func drawStatus() {
        let bar = Rect(x: 0, y: height - statusH, width: width, height: statusH)
        canvas.fill(bar, chrome)
        canvas.line(0, bar.y, width, bar.y, chrome.lighter)
        let count = entries.filter { $0.name != ".." }.count
        let base = "\(count) items" + (selected.isEmpty ? "" : ", \(selected.count) selected")
        let label = "Show all files"
        let checkboxWidth = canvas.textWidth(label) + 28
        showAllRect = Rect(x: max(0, width - checkboxWidth - 8), y: bar.y + 2, width: checkboxWidth, height: statusH - 4)
        let check = Rect(x: showAllRect.x + 4, y: showAllRect.y + 3, width: 13, height: 13)
        canvas.fill(check, RGB(0xFFFFFF))
        canvas.bevel(check, base: RGB(0xFFFFFF), raised: false, thickness: 1)
        if filter.showHidden {
            canvas.line(check.x + 2, check.y + 7, check.x + 5, check.y + 10, Palette.text)
            canvas.line(check.x + 5, check.y + 10, check.x + 11, check.y + 3, Palette.text)
        }
        canvas.text(label, x: check.maxX + 5, baseline: bar.y + statusH - 6, Palette.text)
        canvas.text(fit(status.isEmpty ? base : status, showAllRect.x - 12), x: 6,
                    baseline: bar.y + statusH - 6, Palette.text)
    }
}
