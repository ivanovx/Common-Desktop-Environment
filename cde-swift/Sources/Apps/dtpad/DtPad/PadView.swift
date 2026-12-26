import CX11
import MotifX11
import DtPadCore
import Foundation

private enum KS {
    static let backSpace: UInt = 0xff08, tab: UInt = 0xff09, returnKey: UInt = 0xff0d, kpEnter: UInt = 0xff8d
    static let escape: UInt = 0xff1b, home: UInt = 0xff50, left: UInt = 0xff51, up: UInt = 0xff52
    static let right: UInt = 0xff53, down: UInt = 0xff54, pageUp: UInt = 0xff55, pageDown: UInt = 0xff56
    static let end: UInt = 0xff57, insert: UInt = 0xff63, delete: UInt = 0xffff, f3: UInt = 0xffc0
}

private struct MenuItem { var id: String; var label: String; var shortcut = ""; var separator = false }

private let menus: [(title: String, items: [MenuItem])] = [
    ("File", [MenuItem(id: "new", label: "New", shortcut: "Ctrl+N"), MenuItem(id: "open", label: "Open...", shortcut: "Ctrl+O"),
              MenuItem(id: "include", label: "Include..."), MenuItem(id: "save", label: "Save", shortcut: "Ctrl+S"),
              MenuItem(id: "saveas", label: "Save As..."), MenuItem(id: "print", label: "Print"),
              MenuItem(id: "exit", label: "Exit", shortcut: "Ctrl+Q", separator: true)]),
    ("Edit", [MenuItem(id: "undo", label: "Undo", shortcut: "Ctrl+Z"), MenuItem(id: "redo", label: "Redo", shortcut: "Ctrl+Y"),
              MenuItem(id: "cut", label: "Cut", shortcut: "Ctrl+X", separator: true), MenuItem(id: "copy", label: "Copy", shortcut: "Ctrl+C"),
              MenuItem(id: "paste", label: "Paste", shortcut: "Ctrl+V"), MenuItem(id: "clear", label: "Clear"),
              MenuItem(id: "delete", label: "Delete"), MenuItem(id: "selectall", label: "Select All", shortcut: "Ctrl+A"),
              MenuItem(id: "find", label: "Find...", shortcut: "Ctrl+F", separator: true), MenuItem(id: "findnext", label: "Find Next", shortcut: "F3"),
              MenuItem(id: "change", label: "Change...", shortcut: "Ctrl+H"), MenuItem(id: "changeall", label: "Change All...")]),
    ("Format", [MenuItem(id: "settings", label: "Settings..."), MenuItem(id: "paragraph", label: "Paragraph"),
                MenuItem(id: "formatall", label: "All")]),
    ("Options", [MenuItem(id: "wrap", label: "Wrap To Fit"), MenuItem(id: "overstrike", label: "Overstrike", shortcut: "Insert"),
                 MenuItem(id: "statusline", label: "Status Line")]),
]

private enum Mode {
    case edit
    case input(label: String, text: [Character], cursor: Int, onEnter: (String) -> Void)
    case confirm(label: String, keys: String, handler: (Character) -> Void)
}

var panicSessionForSignals: PadSession?

final class PadView {
    let session: PadSession
    private let canvas: XCanvas
    private var doc: TextDocument { session.doc }

    private var width = 0, height = 0
    private let menuH = 22, barH = 20, sbW = 12, pad = 4
    private var charW = 7, lineH = 14
    private var topLine = 0, leftCol = 0
    private var desiredCol = 0
    private var layoutCache: (version: Int, columns: Int?, layout: LineLayout)?
    private var mode = Mode.edit
    private var message: (text: String, error: Bool)?
    private var openMenu: Int?
    private var hoverItem: Int?
    private var dragging = false
    private var lastClick: (pos: Int, time: Date)?
    private var running = true
    private var needsRedraw = true
    private var caretOn = true
    private var lastBlink = Date()
    /// The caret stops blinking (and the editor stops waking up) this long
    /// after the last key press.
    private var lastTyping = Date()
    private var isBlinking: Bool { Date().timeIntervalSince(lastTyping) < 10 }
    private var wmDelete: Atom = 0
    private var formatSettings = FormatSettings()
    private var lastFind = ""
    private var lastChange = ""
    private var menuRects: [Rect] = []
    private var itemRects: [(Rect, MenuItem)] = []

    init?(session: PadSession) {
        self.session = session
        guard let d = XOpenDisplay(nil),
              let c = XCanvas(display: d, fonts: ["-misc-fixed-medium-r-normal--13-*-*-*-c-*-iso8859-1", "fixed", "6x13"])
        else { FileHandle.standardError.write(Data("dtpad: cannot open X display\n".utf8)); return nil }
        canvas = c
        charW = c.charWidth
        lineH = c.fontHeight + 1
        width = 80 * charW + 2 * pad + sbW
        height = menuH + 24 * lineH + barH
    }

    // MARK: - Цикъл

    func run(exitAfter: Double? = nil) {
        let mask = XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask | XConst.exposureMask
            | XConst.structureNotifyMask | XConst.keyPressMask
        let win = canvas.makeWindow(x: 120, y: 120, width: width, height: height, overrideRedirect: false, eventMask: mask)
        canvas.attach(window: win, width: width, height: height)
        wmDelete = canvas.atom("WM_DELETE_WINDOW")
        XSetWMProtocols(canvas.display, win, &wmDelete, 1)
        var hint = XClassHint(res_name: strdup("dtpad"), res_class: strdup("Dtpad"))
        XSetClassHint(canvas.display, win, &hint)
        XMapRaised(canvas.display, win)
        session.wrapColumns = textColumns
        syncTitle()
        showSessionMessages()

        let started = Date()
        let fd = XConnectionNumber(canvas.display)
        while running {
            while XPending(canvas.display) > 0 {
                var ev = XEvent()
                XNextEvent(canvas.display, &ev)
                handle(&ev)
            }
            if isBlinking {
                if Date().timeIntervalSince(lastBlink) > 0.5 { lastBlink = Date(); caretOn.toggle(); needsRedraw = true }
            } else if !caretOn {
                caretOn = true; needsRedraw = true
            }
            if needsRedraw { redraw() }
            if let t = exitAfter, Date().timeIntervalSince(started) > t { running = false }
            // Sleep until an event or the next caret blink. QueuedAfterFlush
            // sends the buffered requests and catches events Xlib already read.
            guard running, XEventsQueued(canvas.display, 2) == 0, !needsRedraw else { continue }
            var wake: Date? = isBlinking ? lastBlink.addingTimeInterval(0.5) : nil
            if let t = exitAfter { wake = min(wake ?? .distantFuture, started.addingTimeInterval(t)) }
            let timeout = wake.map { Int32(max(0, min(60_000, ($0.timeIntervalSinceNow * 1000).rounded(.up)))) } ?? -1
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            _ = poll(&pfd, 1, timeout)
        }
    }

    private func syncTitle() { XStoreName(canvas.display, canvas.window, session.title) }

    // MARK: - Геометрия

    private var textRect: Rect { Rect(x: 0, y: menuH, width: width - sbW, height: max(lineH, height - menuH - barH)) }
    private var textColumns: Int { max(8, (textRect.width - 2 * pad) / charW) }
    private var rows: Int { max(1, textRect.height / lineH) }

    private var layout: LineLayout {
        let cols: Int? = session.options.wrapToFit ? textColumns : nil
        if let c = layoutCache, c.version == doc.version, c.columns == cols { return c.layout }
        let l = LineLayout(doc, columns: cols)
        layoutCache = (doc.version, cols, l)
        return l
    }

    /// Показвана колона (с табове до 8) на офсет в рамките на реда.
    private func displayColumn(_ lineStart: Int, _ pos: Int) -> Int {
        var col = 0
        var i = lineStart
        while i < pos && i < doc.count {
            col += doc.scalars[i] == "\t" ? 8 - col % 8 : 1
            i += 1
        }
        return col
    }

    /// Офсетът, чиято граница е най-близо до показваната колона `target` (x е вече закръглен).
    private func offsetFor(column target: Int, in line: VisualLine) -> Int {
        var col = 0, i = line.start
        let limit = line.soft && line.end > line.start ? line.end - 1 : line.end
        while i < limit {
            if col >= target { return i }
            col += doc.scalars[i] == "\t" ? 8 - col % 8 : 1
            i += 1
        }
        return limit
    }

    private func position(atX x: Int, y: Int) -> Int {
        let l = layout
        let row = max(0, min(l.lines.count - 1, (y - textRect.y) / lineH + topLine))
        let col = max(0, (x - pad + charW / 2) / charW + leftCol)
        return offsetFor(column: col, in: l.lines[row])
    }

    private func ensureCursorVisible() {
        let l = layout
        let i = l.index(of: doc.cursor)
        if i < topLine { topLine = i }
        if i >= topLine + rows { topLine = i - rows + 1 }
        topLine = max(0, min(topLine, max(0, l.lines.count - rows)))
        if !session.options.wrapToFit {
            let col = displayColumn(l.lines[i].start, doc.cursor)
            let vis = textColumns
            if col < leftCol { leftCol = col }
            if col >= leftCol + vis - 1 { leftCol = col - vis + 2 }
        } else { leftCol = 0 }
        needsRedraw = true
    }

    // MARK: - Събития

    private func handle(_ ev: inout XEvent) {
        DisplayScale.toLogical(&ev)
        switch ev.type {
        case XConst.expose: if ev.xexpose.count == 0 { needsRedraw = true }
        case XConst.configureNotify:
            let w = Int(ev.xconfigure.width), h = Int(ev.xconfigure.height)
            if w != width || h != height {
                width = w; height = h
                canvas.resizeBuffer(width: w, height: h)
                session.wrapColumns = textColumns
                ensureCursorVisible()
            }
        case XConst.clientMessage: if ev.xclient.data.l.0 == Int(wmDelete) { requestExit() }
        case XConst.buttonPress: onPress(ev.xbutton)
        case XConst.buttonRelease: dragging = false
        case XConst.motionNotify: onMotion(ev.xmotion)
        case XConst.keyPress: onKey(&ev)
        default: break
        }
    }

    private func onPress(_ e: XButtonEvent) {
        let x = Int(e.x), y = Int(e.y)
        if e.button == 4 { topLine = max(0, topLine - 3); needsRedraw = true; return }
        if e.button == 5 { topLine = min(max(0, layout.lines.count - rows), topLine + 3); needsRedraw = true; return }
        guard e.button == 1 else { return }

        if y < menuH {
            if let i = menuRects.firstIndex(where: { $0.contains(x, y) }) { openMenu = openMenu == i ? nil : i } else { openMenu = nil }
            needsRedraw = true; return
        }
        if openMenu != nil {
            if let (_, item) = itemRects.first(where: { $0.0.contains(x, y) }) { openMenu = nil; perform(item.id) }
            else { openMenu = nil }
            needsRedraw = true; return
        }
        guard case .edit = mode else { return }
        if x >= width - sbW, y >= menuH, y < height - barH {
            let total = max(1, layout.lines.count - rows)
            topLine = max(0, min(total, (y - menuH) * total / max(1, textRect.height)))
            needsRedraw = true; return
        }
        guard textRect.contains(x, y) else { return }
        let pos = position(atX: x, y: y)
        if e.state & XConst.shiftMask != 0 { doc.setCursor(pos, extendSelection: true) }
        else if let lc = lastClick, lc.pos == pos, Date().timeIntervalSince(lc.time) < 0.4 { selectWord(at: pos); lastClick = nil; needsRedraw = true; return }
        else { doc.setCursor(pos); dragging = true }
        lastClick = (pos, Date())
        message = nil
        desiredCol = layout.column(of: doc.cursor)
        needsRedraw = true
    }

    private func onMotion(_ e: XMotionEvent) {
        let x = Int(e.x), y = Int(e.y)
        if openMenu != nil {
            if y < menuH, let i = menuRects.firstIndex(where: { $0.contains(x, y) }), i != openMenu { openMenu = i; needsRedraw = true }
            let h = itemRects.firstIndex(where: { $0.0.contains(x, y) })
            if h != hoverItem { hoverItem = h; needsRedraw = true }
            return
        }
        if dragging, e.state & XConst.button1Mask != 0 {
            let cy = max(textRect.y, min(textRect.maxY - 1, y))
            if y < textRect.y { topLine = max(0, topLine - 1) }
            if y >= textRect.maxY { topLine = min(max(0, layout.lines.count - rows), topLine + 1) }
            doc.setCursor(position(atX: x, y: cy), extendSelection: true)
            needsRedraw = true
        }
    }

    private func selectWord(at pos: Int) {
        func isWord(_ s: Unicode.Scalar) -> Bool { s.properties.isAlphabetic || ("0"..."9").contains(s) || s == "_" }
        var a = pos, b = pos
        while a > 0 && isWord(doc.scalars[a - 1]) { a -= 1 }
        while b < doc.count && isWord(doc.scalars[b]) { b += 1 }
        if a == b { return }
        doc.select(a..<b)
    }

    // MARK: - Клавиатура

    private func onKey(_ ev: inout XEvent) {
        var k = ev.xkey
        var buf = [CChar](repeating: 0, count: 32)
        var sym: KeySym = 0
        let n = Int(XLookupString(&k, &buf, 32, &sym, nil))
        let ctrl = k.state & XConst.controlMask != 0
        let shift = k.state & XConst.shiftMask != 0
        caretOn = true; lastBlink = Date(); lastTyping = lastBlink; needsRedraw = true

        if case .input = mode { inputKey(sym, n, buf); return }
        if case .confirm(_, let keys, let handler) = mode {
            if sym == KS.escape { mode = .edit; return }
            if n > 0, let c = String(validatingUTF8: Array(buf[0..<n]) + [0])?.lowercased().first, keys.contains(c) { mode = .edit; handler(c) }
            return
        }
        if openMenu != nil { if sym == KS.escape { openMenu = nil }; return }
        message = nil

        if ctrl, sym >= 0x61, sym <= 0x7a {
            switch Character(UnicodeScalar(UInt8(sym))) {
            case "s": perform("save"); case "o": perform("open"); case "n": perform("new"); case "q": perform("exit")
            case "z": perform("undo"); case "y": perform("redo"); case "x": perform("cut"); case "c": perform("copy")
            case "v": perform("paste"); case "a": perform("selectall"); case "f": perform("find"); case "g": perform("findnext")
            case "h": perform("change")
            default: break
            }
            return
        }

        switch sym {
        case KS.left: move(shift: shift) { ctrl ? self.wordBefore($0) : max(0, $0 - 1) }; return
        case KS.right: move(shift: shift) { ctrl ? self.wordAfter($0) : min(self.doc.count, $0 + 1) }; return
        case KS.up, KS.down, KS.pageUp, KS.pageDown:
            let d = (sym == KS.up || sym == KS.pageUp ? -1 : 1) * (sym == KS.pageUp || sym == KS.pageDown ? max(1, rows - 1) : 1)
            let target = layout.move(from: doc.cursor, by: d, desiredColumn: desiredCol)
            doc.setCursor(target, extendSelection: shift)
            ensureCursorVisible(); return
        case KS.home:
            let l = layout.lines[layout.index(of: doc.cursor)]
            doc.setCursor(ctrl ? 0 : l.start, extendSelection: shift); desiredCol = 0; ensureCursorVisible(); return
        case KS.end:
            let l = layout.lines[layout.index(of: doc.cursor)]
            doc.setCursor(ctrl ? doc.count : (l.soft ? max(l.start, l.end - 1) : l.end), extendSelection: shift)
            desiredCol = layout.column(of: doc.cursor); ensureCursorVisible(); return
        case KS.insert: perform("overstrike"); return
        case KS.f3: perform("findnext"); return
        case KS.backSpace: doc.deleteBackward()
        case KS.delete: doc.deleteForward()
        case KS.returnKey, KS.kpEnter: doc.insert("\n")
        case KS.tab: doc.insert("\t")
        default:
            guard n > 0 else { return }
            let scalars = (0..<n).compactMap { i -> Character? in
                let b = UInt8(bitPattern: buf[i]); return b >= 32 && b != 127 ? Character(UnicodeScalar(b)) : nil
            }
            doc.insert(String(scalars))
        }
        desiredCol = layout.column(of: doc.cursor)
        ensureCursorVisible()
    }

    private func move(shift: Bool, _ f: (Int) -> Int) {
        doc.setCursor(f(doc.cursor), extendSelection: shift)
        desiredCol = layout.column(of: doc.cursor)
        ensureCursorVisible()
    }

    private func isWordScalar(_ s: Unicode.Scalar) -> Bool { s.properties.isAlphabetic || ("0"..."9").contains(s) || s == "_" }
    private func wordBefore(_ p: Int) -> Int {
        var i = p
        while i > 0 && !isWordScalar(doc.scalars[i - 1]) { i -= 1 }
        while i > 0 && isWordScalar(doc.scalars[i - 1]) { i -= 1 }
        return i
    }
    private func wordAfter(_ p: Int) -> Int {
        var i = p
        while i < doc.count && !isWordScalar(doc.scalars[i]) { i += 1 }
        while i < doc.count && isWordScalar(doc.scalars[i]) { i += 1 }
        return i
    }

    // MARK: - Подкани

    private func promptInput(_ label: String, initial: String = "", _ onEnter: @escaping (String) -> Void) {
        let chars = Array(initial)
        mode = .input(label: label, text: chars, cursor: chars.count, onEnter: onEnter)
        needsRedraw = true
    }

    private func promptConfirm(_ label: String, keys: String, _ handler: @escaping (Character) -> Void) {
        mode = .confirm(label: label, keys: keys, handler: handler)
        needsRedraw = true
    }

    private func inputKey(_ sym: KeySym, _ n: Int, _ buf: [CChar]) {
        guard case .input(let label, var text, var cur, let onEnter) = mode else { return }
        switch sym {
        case KS.escape: mode = .edit; return
        case KS.returnKey, KS.kpEnter: mode = .edit; onEnter(String(text)); return
        case KS.backSpace: if cur > 0 { text.remove(at: cur - 1); cur -= 1 }
        case KS.delete: if cur < text.count { text.remove(at: cur) }
        case KS.left: cur = max(0, cur - 1)
        case KS.right: cur = min(text.count, cur + 1)
        case KS.home: cur = 0
        case KS.end: cur = text.count
        default:
            if n > 0 {
                for i in 0..<n {
                    let b = UInt8(bitPattern: buf[i])
                    if b >= 32 && b != 127 { text.insert(Character(UnicodeScalar(b)), at: cur); cur += 1 }
                }
            }
        }
        mode = .input(label: label, text: text, cursor: cur, onEnter: onEnter)
    }

    private func showSessionMessages() {
        let msgs = session.drainMessages()
        if let m = msgs.last { message = (m.text, m.severity == .error) }
        syncTitle()
        needsRedraw = true
    }

    private func say(_ s: String, error: Bool = false) { message = (s, error); needsRedraw = true }

    // MARK: - Команди

    private var defaultPath: String {
        session.fileName ?? FileManager.default.currentDirectoryPath + "/"
    }

    private func guardUnsaved(_ then: @escaping () -> Void) {
        guard doc.modified else { then(); return }
        promptConfirm("Save changes? (y)es (n)o  Esc=cancel", keys: "yn") { c in
            if c == "y" { self.save(then: then) } else { then() }
        }
    }

    private func requestExit() {
        switch session.closeDecision() {
        case .close: running = false
        case .stay(let m): say(m, error: true)
        case .askUser:
            promptConfirm("Save changes? (y)es (n)o  Esc=cancel", keys: "yn") { c in
                if c == "y" { self.save(then: { self.running = false }) } else { self.running = false }
            }
        }
    }

    private func save(then: (() -> Void)? = nil) {
        guard session.fileName != nil else { saveAs(then: then); return }
        if session.options.wrapToFit {
            promptConfirm("Insert line breaks at wrap points? (y)es (n)o", keys: "yn") { c in
                self.session.saveWithNewlines = c == "y"
                self.doSave(then)
            }
        } else { doSave(then) }
    }

    private func doSave(_ then: (() -> Void)?) {
        let st = session.save()
        showSessionMessages()
        if st == .ok { say("Saved"); then?() }
    }

    private func saveAs(then: (() -> Void)? = nil) {
        promptInput("Save as: ", initial: defaultPath) { path in
            guard !path.isEmpty else { return }
            let st = self.session.saveAs(path)
            if st == .fileExists {
                self.promptConfirm("\(path) exists. Overwrite? (y)es (n)o", keys: "yn") { c in
                    guard c == "y" else { return }
                    let r = self.session.saveAs(path, overwrite: true)
                    self.showSessionMessages()
                    if r == .ok { self.say("Saved"); then?() }
                }
            } else {
                self.showSessionMessages()
                if st == .ok { self.say("Saved"); then?() }
            }
        }
    }

    private func perform(_ id: String) {
        let editable = !session.options.viewOnly
        switch id {
        case "new": guardUnsaved { self.session.newDocument(); self.syncTitle(); self.topLine = 0; self.needsRedraw = true }
        case "open":
            guardUnsaved {
                self.promptInput("Open file: ", initial: self.session.pathDir.isEmpty ? FileManager.default.currentDirectoryPath + "/" : self.session.pathDir) { p in
                    guard !p.isEmpty else { return }
                    self.session.load(p); self.topLine = 0; self.ensureCursorVisible(); self.showSessionMessages()
                }
            }
        case "include" where editable:
            promptInput("Include file: ", initial: session.pathDir) { p in
                guard !p.isEmpty else { return }
                self.session.include(p); self.ensureCursorVisible(); self.showSessionMessages()
            }
        case "save": save()
        case "saveas": saveAs()
        case "print": printText()
        case "exit": requestExit()
        case "undo" where editable: doc.undo()
        case "redo" where editable: doc.redo()
        case "cut" where editable: doc.cut()
        case "copy": doc.copy()
        case "paste" where editable: doc.paste()
        case "clear" where editable: doc.clearSelection()
        case "delete" where editable: doc.deleteSelection()
        case "selectall": doc.selectAll()
        case "find": promptInput("Find: ", initial: lastFind) { p in self.lastFind = p; self.findNext() }
        case "findnext": if lastFind.isEmpty { perform("find") } else { findNext() }
        case "change" where editable: change(all: false)
        case "changeall" where editable: change(all: true)
        case "settings": promptInput("Margins left,right,alignment: ", initial: "\(formatSettings.leftMargin),\(formatSettings.rightMargin),\(formatSettings.alignment.rawValue)") { s in
            let p = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if p.count >= 2, let l = Int(p[0]), let r = Int(p[1]), l >= 1, r > l {
                self.formatSettings.leftMargin = l; self.formatSettings.rightMargin = r
                if p.count > 2, let a = TextAlignment(rawValue: p[2]) { self.formatSettings.alignment = a }
                self.say("Format settings updated")
            } else { self.say("Invalid settings (left,right[,left|right|justify|center])", error: true) }
        }
        case "paragraph" where editable: if !doc.formatParagraph(formatSettings) { say("No paragraph to format") }
        case "formatall" where editable: doc.formatAll(formatSettings)
        case "wrap": session.options.wrapToFit.toggle(); session.wrapColumns = textColumns; leftCol = 0
        case "overstrike": session.options.overstrike.toggle(); doc.overstrike = session.options.overstrike
        case "statusline": session.options.statusLine.toggle()
        default: break
        }
        ensureCursorVisible()
        desiredCol = layout.column(of: doc.cursor)
        needsRedraw = true
    }

    private func findNext() {
        if doc.find(lastFind, forward: true, caseSensitive: true, wrap: true) { ensureCursorVisible() }
        else { say("'\(lastFind)' not found", error: true) }
    }

    private func change(all: Bool) {
        promptInput("Find: ", initial: lastFind) { f in
            guard !f.isEmpty else { return }
            self.lastFind = f
            self.promptInput("Change to: ", initial: self.lastChange) { t in
                self.lastChange = t
                if all { self.say("Changed \(self.doc.changeAll(f, to: t)) occurrence(s)") }
                else {
                    if !self.doc.change(f, to: t) { _ = self.doc.find(f) }
                    if self.doc.change(f, to: t) { _ = self.doc.find(f) }
                    self.say(self.doc.hasSelection ? "Replaced; next match selected" : "Replaced")
                }
                self.ensureCursorVisible()
            }
        }
    }

    private func printText() {
        let tmp = NSTemporaryDirectory() + "dtpad-print-\(getpid()).txt"
        guard (try? doc.text.write(toFile: tmp, atomically: true, encoding: .utf8)) != nil else { say("Unable to create a temporary file.", error: true); return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "(lp '\(tmp)' || lpr '\(tmp)'); rm -f '\(tmp)'"]
        do { try p.run(); say("Sent to printer") } catch { say("\(error)", error: true) }
    }

    // MARK: - Рисуване

    private let chrome = RGB(0xAEB2C3), paper = RGB(0xFFFFFF), selBG = RGB(0x4A5A8A)

    private func redraw() {
        needsRedraw = false
        canvas.fill(Rect(x: 0, y: 0, width: width, height: height), paper)
        drawText()
        drawScrollbar()
        drawBar()
        drawMenuBar()
        if openMenu != nil { drawDropdown() }
        canvas.present()
    }

    private func latin1(_ line: VisualLine) -> (bytes: [CChar], cols: [Int]) {
        var bytes: [CChar] = [], cols: [Int] = [0]
        var col = 0
        for i in line.start..<line.end {
            let s = doc.scalars[i]
            if s == "\t" { let w = 8 - col % 8; bytes += Array(repeating: 32, count: w); col += w }
            else { bytes.append(s.value < 256 && s.value >= 32 ? CChar(bitPattern: UInt8(s.value)) : 63); col += 1 }
            cols.append(col)
        }
        return (bytes, cols)
    }

    private func drawText() {
        let l = layout
        let sel = doc.selection
        for r in 0..<rows {
            let idx = topLine + r
            guard idx < l.lines.count else { break }
            let line = l.lines[idx]
            let y = textRect.y + r * lineH
            let (bytes, cols) = latin1(line)
            let skip = min(leftCol, bytes.count)
            let baseX = pad - leftCol * charW

            if let s = sel, s.upperBound > line.start, s.lowerBound <= line.end {
                let lo = max(s.lowerBound, line.start) - line.start
                let hi = min(s.upperBound, line.end) - line.start
                let nlSelected = !line.soft && s.upperBound > line.end        // селекцията обхваща и новия ред
                if hi > lo || nlSelected {
                    let x1 = max(0, baseX + cols[lo] * charW)
                    var x2 = baseX + cols[hi] * charW
                    if nlSelected { x2 += charW }
                    canvas.fill(Rect(x: x1, y: y, width: max(0, min(x2, textRect.width) - x1), height: lineH), selBG)
                }
            }
            canvas.textBytes(Array(bytes[skip...]), x: pad, baseline: y + canvas.fontAscent, Palette.text)
            if let s = sel, s.upperBound > line.start, s.lowerBound < line.end {
                let lo = max(s.lowerBound, line.start) - line.start
                let hi = min(s.upperBound, line.end) - line.start
                let from = max(cols[lo], skip), to = max(from, cols[hi])
                if to > from, from < bytes.count {
                    canvas.textBytes(Array(bytes[from..<min(to, bytes.count)]), x: baseX + from * charW,
                                     baseline: y + canvas.fontAscent, RGB(0xFFFFFF))
                }
            }
        }
        // курсор
        if case .edit = mode, openMenu == nil {
            let i = l.index(of: doc.cursor)
            if i >= topLine, i < topLine + rows {
                let line = l.lines[i]
                let col = displayColumn(line.start, doc.cursor) - leftCol
                let x = pad + col * charW, y = textRect.y + (i - topLine) * lineH
                if caretOn {
                    if doc.overstrike { canvas.fill(Rect(x: x, y: y, width: charW, height: lineH), RGB(0x303030)) }
                    else { canvas.fill(Rect(x: x, y: y, width: 2, height: lineH), Palette.text) }
                    if doc.overstrike, doc.cursor < doc.count, doc.scalars[doc.cursor] != "\n" {
                        let s = doc.scalars[doc.cursor]
                        canvas.textBytes([s.value < 256 && s.value >= 32 ? CChar(bitPattern: UInt8(s.value)) : 63], x: x,
                                         baseline: y + canvas.fontAscent, RGB(0xFFFFFF))
                    }
                }
            }
        }
    }

    private func drawScrollbar() {
        let track = Rect(x: width - sbW, y: menuH, width: sbW, height: textRect.height)
        canvas.fill(track, chrome.darker.scaled(1.4))
        let total = layout.lines.count
        guard total > rows else { return }
        let th = max(16, track.height * rows / total)
        let ty = track.y + (track.height - th) * topLine / max(1, total - rows)
        let thumb = Rect(x: track.x, y: ty, width: sbW, height: th)
        canvas.fill(thumb, chrome)
        canvas.bevel(thumb, base: chrome, raised: true, thickness: 1)
    }

    private func drawBar() {
        let bar = Rect(x: 0, y: height - barH, width: width, height: barH)
        canvas.fill(bar, chrome)
        canvas.line(0, bar.y, width, bar.y, chrome.lighter)
        let base = bar.y + barH - 6
        switch mode {
        case .input(let label, let text, let cur, _):
            let s = label + String(text)
            canvas.text(s, x: 6, baseline: base, Palette.text)
            if caretOn { canvas.fill(Rect(x: 6 + canvas.textWidth(label + String(text.prefix(cur))), y: bar.y + 3, width: 1, height: barH - 6), Palette.text) }
        case .confirm(let label, _, _):
            canvas.text(label, x: 6, baseline: base, Palette.text)
        case .edit:
            if let m = message {
                canvas.text(m.text, x: 6, baseline: base, m.error ? RGB(0x900000) : Palette.text)
            } else if session.options.statusLine {
                let lc = doc.lineAndColumn(doc.cursor)
                var s = "Line: \(lc.line)  Column: \(lc.column)"
                if doc.modified { s += "  [Modified]" }
                if doc.overstrike { s += "  [Overstrike]" }
                if !session.statusMessage.isEmpty { s += "  " + session.statusMessage }
                canvas.text(s, x: 6, baseline: base, Palette.text)
            }
        }
    }

    private func drawMenuBar() {
        canvas.fill(Rect(x: 0, y: 0, width: width, height: menuH), chrome)
        canvas.line(0, menuH - 1, width, menuH - 1, chrome.darker)
        menuRects = []
        var x = 4
        for (i, m) in menus.enumerated() {
            let w = canvas.textWidth(m.title) + 16
            let r = Rect(x: x, y: 1, width: w, height: menuH - 2)
            if openMenu == i { canvas.bevel(r, base: chrome, raised: false, thickness: 1) }
            canvas.centeredText(m.title, in: r, Palette.text)
            menuRects.append(r)
            x += w + 2
        }
    }

    private func isEnabled(_ id: String) -> Bool {
        let editable = !session.options.viewOnly
        switch id {
        case "undo": return editable && doc.canUndo
        case "redo": return editable && doc.canRedo
        case "cut", "clear", "delete": return editable && doc.hasSelection
        case "copy": return doc.hasSelection
        case "paste", "include", "change", "changeall", "paragraph", "formatall": return editable
        default: return true
        }
    }

    private func checked(_ id: String) -> Bool {
        switch id {
        case "wrap": return session.options.wrapToFit
        case "overstrike": return doc.overstrike
        case "statusline": return session.options.statusLine
        default: return false
        }
    }

    private func drawDropdown() {
        guard let m = openMenu else { return }
        let items = menus[m].items
        let w = (items.map { canvas.textWidth($0.label + "    " + $0.shortcut) }.max() ?? 80) + 40
        let rowH = 20
        let x = menuRects[m].x
        let box = Rect(x: x, y: menuH, width: w, height: items.count * rowH + 4)
        canvas.fill(box, chrome)
        canvas.bevel(box, base: chrome, raised: true, thickness: 2)
        itemRects = []
        for (i, it) in items.enumerated() {
            let r = Rect(x: box.x + 2, y: box.y + 2 + i * rowH, width: box.width - 4, height: rowH)
            if it.separator && i > 0 { canvas.line(r.x + 2, r.y, r.maxX - 2, r.y, chrome.darker) }
            let on = isEnabled(it.id)
            if hoverItem == i && on { canvas.fill(r, RGB(0x7A8BB5)) }
            let color = !on ? chrome.darker : (hoverItem == i ? RGB(0xFFFFFF) : Palette.text)
            if checked(it.id) { canvas.text("*", x: r.x + 6, baseline: r.y + rowH - 6, color) }
            canvas.text(it.label, x: r.x + 18, baseline: r.y + rowH - 6, color)
            if !it.shortcut.isEmpty { canvas.text(it.shortcut, x: r.maxX - canvas.textWidth(it.shortcut) - 6, baseline: r.y + rowH - 6, color) }
            if on { itemRects.append((r, it)) }
        }
    }
}

/// X IO грешка (сървърът изчезна) -> PanicSave.
func XSetIOErrorHandlerHook() {
    XSetIOErrorHandler { _ in
        panicSessionForSignals?.panicSave()
        _exit(1)
    }
}
