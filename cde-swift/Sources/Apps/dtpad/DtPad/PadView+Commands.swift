import CX11
import MotifX11
import DtPadCore
import Foundation

extension PadView {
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

    func inputKey(_ sym: KeySym, _ typed: String?) {
        guard case .input(let label, var text, var cur, let onEnter) = mode else { return }
        switch sym {
        case XKey.escape: mode = .edit; return
        case XKey.enter, XKey.keypadEnter: mode = .edit; onEnter(String(text)); return
        case XKey.backSpace: if cur > 0 { text.remove(at: cur - 1); cur -= 1 }
        case XKey.delete: if cur < text.count { text.remove(at: cur) }
        case XKey.left: cur = max(0, cur - 1)
        case XKey.right: cur = min(text.count, cur + 1)
        case XKey.home: cur = 0
        case XKey.end: cur = text.count
        default:
            if let character = typed?.first { text.insert(character, at: cur); cur += 1 }
        }
        mode = .input(label: label, text: text, cursor: cur, onEnter: onEnter)
    }

    func showSessionMessages() {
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

    func requestExit() {
        switch session.closeDecision() {
        case .close: running = false
        case .stay(let m): say(m, error: true)
        case .askUser:
            promptConfirm("Save changes? (y)es (n)o  Esc=cancel", keys: "yn") { c in
                if c == "y" { self.save(then: { self.running = false }) } else { self.running = false }
            }
        }
    }

    func save(then: (() -> Void)? = nil) {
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

    /// Text from the clipboard, at the cursor of the document or of the prompt.
    func pasted(_ text: String) {
        if case .input(let label, var line, let cursor, let onEnter) = mode {
            let added = Array(text.prefix { !$0.isNewline })
            line.insert(contentsOf: added, at: cursor)
            mode = .input(label: label, text: line, cursor: cursor + added.count, onEnter: onEnter)
        } else {
            guard case .edit = mode, !session.options.viewOnly else { return }
            doc.insertBlock(text)
            ensureCursorVisible()
            desiredCol = layout.column(of: doc.cursor)
        }
        needsRedraw = true
    }

    func perform(_ id: String, time: Time = 0) {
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
        case "cut" where editable:
            clipboard.copy(doc.selectedText, time: time)
            doc.deleteSelection()
        case "copy": clipboard.copy(doc.selectedText, time: time)
        case "paste" where editable: clipboard.paste(time: time) { [weak self] in self?.pasted($0) }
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

    func change(all: Bool) {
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
}
