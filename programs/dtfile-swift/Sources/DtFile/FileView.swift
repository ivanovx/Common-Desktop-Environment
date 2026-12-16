import CX11
import DtFileCore
import Foundation

private enum Keys {
    static let backSpace: UInt = 0xff08
    static let returnKey: UInt = 0xff0d
    static let delete: UInt = 0xffff
    static let f5: UInt = 0xffc6
    static let escape: UInt = 0xff1b
    static let controlMask: UInt32 = 4
    static let shiftMask: UInt32 = 1
}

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
final class FileView {
    private let canvas: XCanvas
    private let options: DtFileOptions
    private let trash = TrashCan()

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
    private var clipboard: (paths: [String], move: Bool)?
    private var backHistory: [String] = []
    private var forwardHistory: [String] = []
    private var lastClick: (index: Int, time: Date)?
    private var running = true
    private var needsRedraw = true
    private var wmDelete: Atom = 0
    private var lastReload = Date()
    private var activeMenu: String?
    private var locationEditing = false
    private var locationInput = ""
    private var treeExpanded = true

    // геометрия
    private let menuH = 22, toolbarH = 50, pathH = 26, statusH = 22
    private let treeRowH = 20
    private var width: Int, height: Int
    private var buttons: [Button] = []
    private var menuButtons: [Button] = []
    private var menuItems: [Button] = []
    private var treeButtons: [(rect: Rect, path: String, twisty: Rect?, current: Bool)] = []
    private var locationRect = Rect(x: 0, y: 0, width: 0, height: 0)
    private var showAllRect = Rect(x: 0, y: 0, width: 0, height: 0)

    init?(options: DtFileOptions, startPath: String) {
        self.options = options
        guard let display = XOpenDisplay(nil), let c = XCanvas(display: display) else {
            FileHandle.standardError.write(Data("dtfile: не мога да отворя X дисплея\n".utf8))
            return nil
        }
        canvas = c
        currentPath = (startPath as NSString).standardizingPath
        locationInput = currentPath
        restrictedRoot = options.restricted ? currentPath : nil
        filter.showHidden = options.showHidden
        sort = SortSpec(order: options.order, direction: options.direction)
        view = options.view
        width = options.dirWidth
        height = options.dirHeight
    }

    // MARK: - Цикъл

    func run(exitAfter: Double? = nil, onTitle: (String) -> Void = { _ in }) {
        let mask = XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.exposureMask
            | XConst.structureNotifyMask | XConst.keyPressMask
        let win = canvas.makeWindow(x: 100, y: 100, width: width, height: height, overrideRedirect: false, eventMask: mask)
        canvas.attach(window: win, width: width, height: height)
        var classHint = XClassHint(res_name: strdup("dtfile"), res_class: strdup("Dtfile"))
        XSetClassHint(canvas.display, win, &classHint)
        free(classHint.res_name)
        free(classHint.res_class)
        wmDelete = canvas.atom("WM_DELETE_WINDOW")
        XSetWMProtocols(canvas.display, win, &wmDelete, 1)
        XMapRaised(canvas.display, win)
        reload()

        let started = Date()
        let fd = XConnectionNumber(canvas.display)
        while running {
            while XPending(canvas.display) > 0 {
                var ev = XEvent()
                XNextEvent(canvas.display, &ev)
                handle(&ev)
            }
            if options.rereadTime > 0, Date().timeIntervalSince(lastReload) >= Double(options.rereadTime) {
                lastReload = Date()
                reload(keepScroll: true, silent: true)
            }
            if needsRedraw { redraw() }
            if let t = exitAfter, Date().timeIntervalSince(started) > t { running = false }
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            _ = poll(&pfd, 1, 250)
        }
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
        XStoreName(canvas.display, canvas.window, windowTitle)
        clampScroll()
    }

    func navigate(to path: String, recordHistory: Bool = true) {
        let expandedPath = path.hasPrefix("~/")
            ? (NSHomeDirectory() as NSString).appendingPathComponent(String(path.dropFirst(2)))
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
        locationInput = p
        locationEditing = false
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
        if e.type == .brokenLink { status = "Broken link: \(e.linkTarget ?? "")"; needsRedraw = true; return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "xdg-open " + shellQuote(e.path)]
        p.standardInput = FileHandle.nullDevice
        do { try p.run(); status = "Opening: \(e.name)" } catch { status = "\(error)" }
        needsRedraw = true
    }

    private func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private var selectedEntries: [FileEntry] { entries.filter { selected.contains($0.name) && $0.name != ".." } }
    private var inTrash: Bool { currentPath == trash.directory || currentPath.hasPrefix(trash.directory + "/") }

    // MARK: - Действия

    private func perform(_ id: String) {
        switch id {
        case "back": goBack()
        case "forward": goForward()
        case "up": goUp()
        case "home": navigate(to: NSHomeDirectory())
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
        case "mkdir": newFolder()
        case "reread": reload(keepScroll: true)
        case "delete": moveToTrash()
        case "restore": restoreSelected()
        case "empty": emptyTrash()
        case "open":
            if let entry = selectedEntries.first { open(entry) }
        case "copy": copyOrCut(move: false)
        case "cut": copyOrCut(move: true)
        case "paste": paste()
        case "select-all": selected = Set(entries.filter { $0.name != ".." }.map(\.name))
        case "quit": running = false
        case "about": status = "dtfile - CDE file manager"
        default: break
        }
        needsRedraw = true
    }

    private func newFolder() {
        var name = (currentPath as NSString).appendingPathComponent("NewFolder")
        var st = stat()
        if lstat(name, &st) == 0 { name = SyncEngine.generateNewPath(name) }
        do { try FileOps.makeDirectory(name); status = "Created folder \((name as NSString).lastPathComponent)"; reload(keepScroll: true, silent: true) }
        catch { status = "\(error)" }
    }

    private func moveToTrash() {
        let sel = selectedEntries
        guard !sel.isEmpty, !inTrash else { return }
        do {
            try trash.trash(sel.map(\.path))
            status = "Moved to trash: \(sel.count)"
            selected = []
            reload(keepScroll: true, silent: true)
        } catch { status = "\(error)" }
    }

    private func restoreSelected() {
        guard inTrash, let items = try? trash.items() else { return }
        var n = 0
        for e in selectedEntries {
            if let item = items.first(where: { $0.internalName == e.name }) {
                do { try trash.restore(item); n += 1 } catch { status = "\(error)" }
            }
        }
        if n > 0 { status = "Restored: \(n)" }
        reload(keepScroll: true, silent: true)
    }

    private func emptyTrash() {
        guard inTrash else { return }
        do { try trash.empty(); status = "Trash emptied"; reload(silent: true) } catch { status = "\(error)" }
    }

    private func copyOrCut(move: Bool) {
        let sel = selectedEntries
        guard !sel.isEmpty else { return }
        clipboard = (sel.map(\.path), move)
        status = (move ? "Cut: " : "Copied: ") + "\(sel.count)"
    }

    private func paste() {
        guard let cb = clipboard else { return }
        var total = SyncReport()
        for p in cb.paths {
            var o = SyncOptions()
            o.dontDelete = true            // „merge“ като в dtfile
            o.defaultOverwrite = .rename   // без диалог: старото се запазва като име_N
            o.move = cb.move
            let engine = SyncEngine(options: o)
            var isDir: ObjCBool = false
            _ = FileManager.default.fileExists(atPath: p, isDirectory: &isDir)
            // копираме СЪС същото име в текущата папка (target = папка + име)
            let dest = (currentPath as NSString).appendingPathComponent((p as NSString).lastPathComponent)
            var st = stat()
            let finalDest = (lstat(dest, &st) == 0 && dest != p) ? dest : (dest == p ? SyncEngine.generateNewPath(dest) : dest)
            let r = engine.run(from: p, to: finalDest)
            total.files += r.files; total.directories += r.directories; total.errors += r.errors
        }
        if cb.move { clipboard = nil }
        status = total.ok ? "Pasted: \(total.files) files, \(total.directories) folders" : total.errors.joined(separator: "; ")
        reload(keepScroll: true, silent: true)
    }

    // MARK: - Събития

    private func handle(_ ev: inout XEvent) {
        switch ev.type {
        case XConst.expose:
            if ev.xexpose.count == 0 { needsRedraw = true }
        case XConst.configureNotify:
            let w = Int(ev.xconfigure.width), h = Int(ev.xconfigure.height)
            if w != width || h != height {
                width = w; height = h
                canvas.resizeBuffer(width: w, height: h)
                clampScroll(); needsRedraw = true
            }
        case XConst.clientMessage:
            if ev.xclient.data.l.0 == Int(wmDelete) { running = false }
        case XConst.buttonPress:
            onClick(ev.xbutton)
        case XConst.keyPress:
            onKey(&ev)
        default: break
        }
    }

    private func onClick(_ e: XButtonEvent) {
        let x = Int(e.x), y = Int(e.y)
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
        guard e.button == 1 else { return }

        if let item = menuItems.first(where: { $0.rect.contains(x, y) }) {
            activeMenu = nil
            perform(item.id)
            return
        }
        if let menu = menuButtons.first(where: { $0.rect.contains(x, y) }) {
            activeMenu = activeMenu == menu.id ? nil : menu.id
            needsRedraw = true
            return
        }
        if activeMenu != nil {
            activeMenu = nil
            needsRedraw = true
        }
        if let b = buttons.first(where: { $0.rect.contains(x, y) }) { perform(b.id); return }
        if locationRect.contains(x, y) {
            locationEditing = true
            locationInput = currentPath
            XSetInputFocus(canvas.display, canvas.window, 2, 0)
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

        guard let idx = itemIndex(atX: x, y: y) else {
            if filePaneRect.contains(x, y) { selected = []; anchor = nil; needsRedraw = true }
            return
        }
        let entry = entries[idx]
        let now = Date()
        if let last = lastClick, last.index == idx, now.timeIntervalSince(last.time) < 0.4 {
            lastClick = nil
            open(entry)
            return
        }
        lastClick = (idx, now)

        if e.state & Keys.controlMask != 0 {
            if selected.contains(entry.name) { selected.remove(entry.name) } else { selected.insert(entry.name) }
            anchor = idx
        } else if e.state & Keys.shiftMask != 0, let a = anchor {
            for i in min(a, idx)...max(a, idx) { selected.insert(entries[i].name) }
        } else {
            selected = [entry.name]
            anchor = idx
        }
        needsRedraw = true
    }

    private func onKey(_ ev: inout XEvent) {
        var k = ev.xkey
        let sym = XLookupKeysym(&k, (k.state & Keys.shiftMask) == 0 ? 0 : 1)
        let ctrl = k.state & Keys.controlMask != 0
        if locationEditing {
            switch sym {
            case Keys.backSpace:
                if !locationInput.isEmpty { locationInput.removeLast() }
            case Keys.returnKey:
                let path = locationInput
                locationEditing = false
                navigate(to: path)
            case Keys.escape:
                locationEditing = false
                locationInput = currentPath
            case 0x61 where ctrl:
                locationInput = ""
            default:
                if !ctrl, sym >= 0x20, sym <= 0x7e,
                   let scalar = UnicodeScalar(UInt32(sym)) {
                    locationInput.unicodeScalars.append(scalar)
                }
            }
            needsRedraw = true
            return
        }
        switch sym {
        case Keys.escape where activeMenu != nil:
            activeMenu = nil
        case Keys.backSpace: goUp()
        case Keys.returnKey: if let e = selectedEntries.first ?? entries.first(where: { selected.contains($0.name) }) { open(e) }
        case Keys.delete: moveToTrash()
        case Keys.f5: reload(keepScroll: true)
        case Keys.escape: selected = []
        case 0x62 where ctrl: goBack()
        case 0x66 where ctrl: goForward()
        case 0x61 where ctrl: selected = Set(entries.filter { $0.name != ".." }.map(\.name))   // Ctrl+A
        case 0x63 where ctrl: copyOrCut(move: false)                                          // Ctrl+C
        case 0x78 where ctrl: copyOrCut(move: true)                                           // Ctrl+X
        case 0x76 where ctrl: paste()                                                         // Ctrl+V
        default: break
        }
        needsRedraw = true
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
        case .largeIcon: return (96, 74)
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
    private let selection = RGB(0x203A9B)
    private let treeBackground = RGB(0xF5F5F5)

    private func redraw() {
        needsRedraw = false
        canvas.fill(Rect(x: 0, y: 0, width: width, height: height), area)

        // The file pane is kept white while the surrounding controls use classic gray chrome.
        for i in entries.indices {
            let r = itemRect(i)
            if r.maxY < contentRect.y || r.y > contentRect.maxY { continue }
            drawItem(entries[i], r)
        }
        drawTree()
        drawScrollbar()
        drawMenuBar()
        drawToolbar()
        drawPathBar()
        drawStatus()
        drawMenuPopup()
        canvas.present()
    }

    private func fit(_ s: String, _ maxW: Int) -> String {
        if canvas.textWidth(s) <= maxW { return s }
        var t = s
        while !t.isEmpty && canvas.textWidth(t + "..") > maxW { t.removeLast() }
        return t + ".."
    }

    private func drawItem(_ e: FileEntry, _ r: Rect) {
        let isSel = selected.contains(e.name)
        let label = e.name
        switch view {
        case .largeIcon:
            if isSel { canvas.fill(Rect(x: r.x + 2, y: r.y + 1, width: r.width - 4, height: r.height - 2), selection) }
            glyph(e, x: r.x + (r.width - 32) / 2, y: r.y + 4, size: 32)
            canvas.centeredText(fit(label, r.width - 6), in: Rect(x: r.x, y: r.y + 40, width: r.width, height: 28),
                                isSel ? RGB(0xFFFFFF) : Palette.text)
        case .smallIcon, .noIcon, .attributes:
            if isSel { canvas.fill(Rect(x: r.x, y: r.y, width: r.width - 2, height: r.height - 1), selection) }
            var tx = r.x + 4
            if view != .noIcon { glyph(e, x: r.x + 2, y: r.y + 2, size: 16); tx = r.x + 24 }
            let text = view == .attributes ? AttributeFormatter.line(e) : label
            canvas.text(fit(text, r.width - (tx - r.x) - 6), x: tx, baseline: r.y + r.height - 6,
                        isSel ? RGB(0xFFFFFF) : Palette.text)
        }
    }

    /// Прости глифове вместо CDE икони: папка, лист, изпълним файл, връзка.
    private func glyph(_ e: FileEntry, x: Int, y: Int, size s: Int) {
        let k = Double(s) / 32
        func px(_ v: Double) -> Int { Int(v * k) }
        switch e.type {
        case .folder, .nonWritableFolder, .dotFolder, .currentFolder, .recursiveLink, .trash:
            let col = e.type == .nonWritableFolder ? RGB(0xB09040) : RGB(0xE8C860)
            canvas.fill(Rect(x: x + px(2), y: y + px(6), width: px(12), height: px(4)), col.darker)
            canvas.fill(Rect(x: x + px(2), y: y + px(9), width: px(28), height: px(19)), col)
            canvas.bevel(Rect(x: x + px(2), y: y + px(9), width: px(28), height: px(19)), base: col, raised: true, thickness: 1)
            if e.name == ".." { canvas.triangle([(x + px(16), y + px(13)), (x + px(10), y + px(21)), (x + px(22), y + px(21))], RGB(0x604010)) }
        default:
            let page = Rect(x: x + px(7), y: y + px(2), width: px(18), height: px(27))
            canvas.fill(page, RGB(0xF4F4F4))
            canvas.bevel(page, base: RGB(0xF4F4F4), raised: true, thickness: 1)
            for i in 0..<3 where s >= 24 { canvas.line(x + px(10), y + px(9 + 4 * Double(i)), x + px(22), y + px(9 + 4 * Double(i)), RGB(0x808080)) }
            if e.type == .executable { canvas.fill(Rect(x: x + px(12), y: y + px(18), width: px(8), height: px(8)), RGB(0x3C9A50)) }
            if e.type == .brokenLink {
                canvas.line(x + px(8), y + px(4), x + px(24), y + px(27), RGB(0xD04040))
                canvas.line(x + px(24), y + px(4), x + px(8), y + px(27), RGB(0xD04040))
            }
        }
        if e.isSymlink && e.type != .brokenLink {
            canvas.triangle([(x + px(2), y + px(30)), (x + px(12), y + px(30)), (x + px(2), y + px(20))], RGB(0x2040A0))
        }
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

    private func menuEntries(_ id: String) -> [(String, String)] {
        switch id {
        case "file": return [("open", "Open"), ("mkdir", "New Folder"), ("delete", "Move to Trash"), ("quit", "Close")]
        case "edit": return [("copy", "Copy"), ("cut", "Cut"), ("paste", "Paste"), ("select-all", "Select All")]
        case "layout":
            return [("view-icon", "Icon"), ("view-brief", "Brief"), ("view-detailed", "Detailed"),
                    ("view-custom", "Custom"), ("sort-name", "Sort by Name"), ("sort-type", "Sort by Type"),
                    ("sort-date", "Sort by Date"), ("sort-size", "Sort by Size")]
        case "commands":
            return [("back", "Back"), ("up", "Up"), ("forward", "Forward"), ("reread", "Rescan"),
                    ("home", "Home"), ("trash", "Trash")]
        case "help": return [("about", "About dtfile")]
        default: return []
        }
    }

    private func drawMenuPopup() {
        guard let activeMenu, let parent = menuButtons.first(where: { $0.id == activeMenu }) else {
            menuItems = []
            return
        }
        let entries = menuEntries(activeMenu)
        let menuWidth = min(width, max(150, (entries.map { canvas.textWidth($0.1) }.max() ?? 0) + 24))
        let panel = Rect(x: min(parent.rect.x, max(0, width - menuWidth)), y: menuH,
                         width: menuWidth, height: entries.count * 22 + 4)
        canvas.fill(panel, RGB(0xE5E5E5))
        canvas.bevel(panel, base: RGB(0xE5E5E5), raised: true, thickness: 2)
        menuItems = []
        for (index, entry) in entries.enumerated() {
            let rect = Rect(x: panel.x + 3, y: panel.y + 2 + index * 22, width: panel.width - 6, height: 22)
            canvas.text(entry.1, x: rect.x + 8, baseline: rect.y + 15, Palette.text)
            menuItems.append(Button(id: entry.0, label: entry.1, rect: rect))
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
        let shownPath = locationEditing ? locationInput : currentPath
        let fittedPath = fit(shownPath, locationRect.width - 10)
        canvas.text(fittedPath, x: locationRect.x + 5, baseline: locationRect.y + 15, Palette.text)
        if locationEditing {
            let cursorX = locationRect.x + 5 + canvas.textWidth(fittedPath)
            canvas.line(cursorX, locationRect.y + 4, cursorX, locationRect.maxY - 4, Palette.text)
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
