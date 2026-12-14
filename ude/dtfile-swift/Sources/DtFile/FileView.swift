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
    private var status = ""
    private var clipboard: (paths: [String], move: Bool)?
    private var lastClick: (index: Int, time: Date)?
    private var running = true
    private var needsRedraw = true
    private var wmDelete: Atom = 0
    private var lastReload = Date()

    // геометрия
    private let toolbarH = 28, pathH = 26, statusH = 20
    private var width: Int, height: Int
    private var buttons: [Button] = []
    private var pathButtons: [(rect: Rect, path: String)] = []

    init?(options: DtFileOptions, startPath: String) {
        self.options = options
        guard let display = XOpenDisplay(nil), let c = XCanvas(display: display) else {
            FileHandle.standardError.write(Data("dtfile: не мога да отворя X дисплея\n".utf8))
            return nil
        }
        canvas = c
        currentPath = (startPath as NSString).standardizingPath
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

    func navigate(to path: String) {
        var isDir: ObjCBool = false
        let p = (path as NSString).standardizingPath
        guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue else {
            status = "\(p): not a directory"; needsRedraw = true; return
        }
        if let r = restrictedRoot, !(p == r || p.hasPrefix(r + "/")) {
            status = "Access outside \(r) is restricted"; needsRedraw = true; return
        }
        guard access(p, R_OK) == 0 else { status = "\(p): permission denied"; needsRedraw = true; return }
        currentPath = p
        selected = []; anchor = nil
        reload()
    }

    private func goUp() {
        if let p = IconicPath.parent(of: currentPath, restrictedRoot: restrictedRoot) { navigate(to: p) }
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
        case "up": goUp()
        case "home": navigate(to: NSHomeDirectory())
        case "hidden": filter.showHidden.toggle(); reload(keepScroll: true)
        case "view": view = view.next; clampScroll()
        case "order": sort.order = sort.order.next; reload(keepScroll: true)
        case "dir": sort.direction = sort.direction == .ascending ? .descending : .ascending; reload(keepScroll: true)
        case "trash": navigate(to: trash.directory)
        case "mkdir": newFolder()
        case "reread": reload(keepScroll: true)
        case "delete": moveToTrash()
        case "restore": restoreSelected()
        case "empty": emptyTrash()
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
        if e.button == 4 { scroll -= 40; clampScroll(); needsRedraw = true; return }
        if e.button == 5 { scroll += 40; clampScroll(); needsRedraw = true; return }
        guard e.button == 1 else { return }

        if let b = buttons.first(where: { $0.rect.contains(x, y) }) { perform(b.id); return }
        if let p = pathButtons.first(where: { $0.rect.contains(x, y) }) { navigate(to: p.path); return }

        guard let idx = itemIndex(atX: x, y: y) else {
            if contentRect.contains(x, y) { selected = []; anchor = nil; needsRedraw = true }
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
        let sym = XLookupKeysym(&k, 0)
        let ctrl = k.state & Keys.controlMask != 0
        switch sym {
        case Keys.backSpace: goUp()
        case Keys.returnKey: if let e = selectedEntries.first ?? entries.first(where: { selected.contains($0.name) }) { open(e) }
        case Keys.delete: moveToTrash()
        case Keys.f5: reload(keepScroll: true)
        case Keys.escape: selected = []
        case 0x61 where ctrl: selected = Set(entries.filter { $0.name != ".." }.map(\.name))   // Ctrl+A
        case 0x63 where ctrl: copyOrCut(move: false)                                          // Ctrl+C
        case 0x78 where ctrl: copyOrCut(move: true)                                           // Ctrl+X
        case 0x76 where ctrl: paste()                                                         // Ctrl+V
        default: break
        }
        needsRedraw = true
    }

    // MARK: - Разположение на елементите

    private var contentRect: Rect { Rect(x: 0, y: toolbarH + pathH, width: width, height: max(1, height - toolbarH - pathH - statusH)) }

    private var cell: (w: Int, h: Int) {
        switch view {
        case .largeIcon: return (96, 74)
        case .smallIcon: return (176, 22)
        case .noIcon: return (150, 18)
        case .attributes: return (max(width - 12, 300), 20)
        }
    }

    private var columns: Int { max(1, (width - 12) / cell.w) }
    private var contentHeight: Int { ((entries.count + columns - 1) / columns) * cell.h + 8 }

    private func clampScroll() {
        scroll = max(0, min(scroll, max(0, contentHeight - contentRect.height)))
    }

    private func itemRect(_ i: Int) -> Rect {
        let c = cell, col = i % columns, row = i / columns
        return Rect(x: 6 + col * c.w, y: contentRect.y + 4 + row * c.h - scroll, width: c.w, height: c.h)
    }

    private func itemIndex(atX x: Int, y: Int) -> Int? {
        guard contentRect.contains(x, y) else { return nil }
        for i in entries.indices { let r = itemRect(i); if r.contains(x, y) { return i } }
        return nil
    }

    // MARK: - Рисуване

    private let chrome = RGB(0xAEB2C3)
    private let area = RGB(0xC9CBD6)

    private func redraw() {
        needsRedraw = false
        canvas.fill(Rect(x: 0, y: 0, width: width, height: height), area)

        // елементи (рисуват се първи; лентите ги покриват при превъртане)
        for i in entries.indices {
            let r = itemRect(i)
            if r.maxY < contentRect.y || r.y > contentRect.maxY { continue }
            drawItem(entries[i], r)
        }
        drawScrollbar()
        drawToolbar()
        drawPathBar()
        drawStatus()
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
            if isSel { canvas.fill(Rect(x: r.x + 2, y: r.y + 1, width: r.width - 4, height: r.height - 2), RGB(0x7A8BB5)) }
            glyph(e, x: r.x + (r.width - 32) / 2, y: r.y + 4, size: 32)
            canvas.centeredText(fit(label, r.width - 6), in: Rect(x: r.x, y: r.y + 40, width: r.width, height: 28),
                                isSel ? RGB(0xFFFFFF) : Palette.text)
        case .smallIcon, .noIcon, .attributes:
            if isSel { canvas.fill(Rect(x: r.x, y: r.y, width: r.width - 2, height: r.height - 1), RGB(0x7A8BB5)) }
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

    private func drawToolbar() {
        canvas.fill(Rect(x: 0, y: 0, width: width, height: toolbarH), chrome)
        var items: [(String, String)] = [("up", "Up"), ("home", "Home"), ("hidden", filter.showHidden ? "Hide.." : "Show.."),
                                         ("view", "View:\(view.rawValue.prefix(5))"), ("order", "Ord:\(sort.order.rawValue.prefix(5))"),
                                         ("dir", sort.direction == .ascending ? "Asc" : "Desc"), ("mkdir", "New"),
                                         ("trash", "Trash"), ("reread", "Reread")]
        if inTrash { items += [("restore", "Restore"), ("empty", "Empty")] }
        buttons = []
        var x = 4
        for (id, label) in items {
            let w = canvas.textWidth(label) + 14
            let r = Rect(x: x, y: 3, width: w, height: toolbarH - 6)
            canvas.fill(r, chrome)
            canvas.bevel(r, base: chrome, raised: true, thickness: 2)
            canvas.centeredText(label, in: r, Palette.text)
            buttons.append(Button(id: id, label: label, rect: r))
            x += w + 3
        }
        canvas.line(0, toolbarH - 1, width, toolbarH - 1, chrome.darker)
    }

    private func drawPathBar() {
        let bar = Rect(x: 0, y: toolbarH, width: width, height: pathH)
        canvas.fill(bar, chrome)
        pathButtons = []
        var x = 4
        for c in IconicPath.components(of: currentPath, restrictedRoot: restrictedRoot) {
            let w = canvas.textWidth(c.label) + 12
            let r = Rect(x: x, y: toolbarH + 3, width: w, height: pathH - 6)
            let last = c.path == currentPath
            canvas.bevel(r, base: chrome, raised: !last, thickness: 1)
            canvas.centeredText(c.label, in: r, Palette.text)
            pathButtons.append((r, c.path))
            x += w + 2
            if x > width { break }
        }
        canvas.line(0, toolbarH + pathH - 1, width, toolbarH + pathH - 1, chrome.darker)
    }

    private func drawStatus() {
        let bar = Rect(x: 0, y: height - statusH, width: width, height: statusH)
        canvas.fill(bar, chrome)
        canvas.line(0, bar.y, width, bar.y, chrome.lighter)
        let count = entries.filter { $0.name != ".." }.count
        let base = "\(count) items" + (selected.isEmpty ? "" : ", \(selected.count) selected")
        canvas.text(fit(status.isEmpty ? base : status, width - 10), x: 6, baseline: bar.y + statusH - 6, Palette.text)
    }
}
