import EDSGeometry
import CX11
import MotifX11
import DtPadCore
import Foundation

extension PadView {
    // MARK: - Събития

    func handle(_ ev: inout XEvent) {
        DisplayScale.toLogical(&ev)
        switch ev.type {
        case XEventKind.expose:
            // The back buffer still has the pixels.
            let e = ev.xexpose
            if !needsRedraw { canvas.present([PixelRect(x: Int(e.x), y: Int(e.y), width: Int(e.width), height: Int(e.height))]) }
        case XEventKind.configureNotify:
            let w = Int(ev.xconfigure.width), h = Int(ev.xconfigure.height)
            if w != width || h != height {
                width = w; height = h
                canvas.resizeBuffer(width: w, height: h)
                scene.invalidate()
                session.wrapColumns = textColumns
                ensureCursorVisible()
            }
        case XEventKind.clientMessage: if ev.xclient.data.l.0 == Int(wmDelete) { requestExit() }
        case XEventKind.buttonPress: onPress(ev.xbutton)
        case XEventKind.buttonRelease where ev.xbutton.button == 1:
            // What is selected is for the middle button of all programs.
            if case .edit = mode, dragging || doc.hasSelection { clipboard.copy(doc.selectedText, to: .primary, time: ev.xbutton.time) }
            dragging = false
        case XEventKind.motionNotify: onMotion(ev.xmotion)
        case XEventKind.keyPress: onKey(&ev)
        default: break
        }
    }

    private func onPress(_ e: XButtonEvent) {
        let x = Int(e.x), y = Int(e.y)
        if e.button == 4 { topLine = max(0, topLine - 3); needsRedraw = true; return }
        if e.button == 5 { topLine = min(max(0, layout.lines.count - rows), topLine + 3); needsRedraw = true; return }
        if e.button == 2, openMenu == nil {
            if case .edit = mode {
                guard textRect.contains(x: x, y: y), !session.options.viewOnly else { return }
                doc.setCursor(position(atX: x, y: y))
            }
            clipboard.paste(.primary, time: e.time) { [weak self] in self?.pasted($0) }
            return
        }
        guard e.button == 1 else { return }

        if y < menuH {
            if let i = menuRects.firstIndex(where: { $0.contains(x: x, y: y) }) { openMenu = openMenu == i ? nil : i } else { openMenu = nil }
            needsRedraw = true; return
        }
        if openMenu != nil {
            if let (_, item) = itemRects.first(where: { $0.0.contains(x: x, y: y) }) { openMenu = nil; perform(item.id, time: e.time) }
            else { openMenu = nil }
            needsRedraw = true; return
        }
        guard case .edit = mode else { return }
        if x >= width - sbW, y >= menuH, y < height - barH {
            let total = max(1, layout.lines.count - rows)
            topLine = max(0, min(total, (y - menuH) * total / max(1, textRect.height)))
            needsRedraw = true; return
        }
        guard textRect.contains(x: x, y: y) else { return }
        let pos = position(atX: x, y: y)
        if e.state & XModifierMask.shift != 0 { doc.setCursor(pos, extendSelection: true) }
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
            if y < menuH, let i = menuRects.firstIndex(where: { $0.contains(x: x, y: y) }), i != openMenu { openMenu = i; needsRedraw = true }
            let h = itemRects.firstIndex(where: { $0.0.contains(x: x, y: y) })
            if h != hoverItem { hoverItem = h; needsRedraw = true }
            return
        }
        if dragging, e.state & XModifierMask.button1 != 0 {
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
        _ = XLookupString(&k, &buf, 32, &sym, nil)
        let ctrl = k.state & XModifierMask.control != 0
        let shift = k.state & XModifierMask.shift != 0
        // XLookupString knows Latin-1 only.
        let typed = ctrl || k.state & XModifierMask.alt != 0 ? nil : KeySymbolText.text(for: sym)
        // The letter of a shortcut does not depend on the layout.
        if ctrl { sym = XShortcut.latin(sym, k, canvas.display) }
        let isPaste = ctrl && sym == 0x76 || shift && sym == XKey.insert
        caretOn = true; lastBlink = Date(); lastTyping = lastBlink; needsRedraw = true

        if case .input = mode, isPaste { return clipboard.paste(time: k.time) { [weak self] in self?.pasted($0) } }
        if case .input = mode { inputKey(sym, typed); return }
        if case .confirm(_, let keys, let handler) = mode {
            if sym == XKey.escape { mode = .edit; return }
            if let c = KeySymbolText.text(for: XShortcut.latin(sym, k, canvas.display))?.lowercased().first, keys.contains(c) { mode = .edit; handler(c) }
            return
        }
        if openMenu != nil { if sym == XKey.escape { openMenu = nil }; return }
        message = nil

        if ctrl, sym >= 0x61, sym <= 0x7a {
            switch Character(UnicodeScalar(UInt8(sym))) {
            case "s": perform("save"); case "o": perform("open"); case "n": perform("new"); case "q": perform("exit")
            case "z": perform("undo"); case "y": perform("redo"); case "x": perform("cut", time: k.time); case "c": perform("copy", time: k.time)
            case "v": perform("paste", time: k.time); case "a": perform("selectall"); case "f": perform("find"); case "g": perform("findnext")
            case "h": perform("change")
            default: break
            }
            return
        }

        switch sym {
        case XKey.left: move(shift: shift) { ctrl ? self.wordBefore($0) : max(0, $0 - 1) }; return
        case XKey.right: move(shift: shift) { ctrl ? self.wordAfter($0) : min(self.doc.count, $0 + 1) }; return
        case XKey.up, XKey.down, XKey.pageUp, XKey.pageDown:
            let d = (sym == XKey.up || sym == XKey.pageUp ? -1 : 1) * (sym == XKey.pageUp || sym == XKey.pageDown ? max(1, rows - 1) : 1)
            let target = layout.move(from: doc.cursor, by: d, desiredColumn: desiredCol)
            doc.setCursor(target, extendSelection: shift)
            ensureCursorVisible(); return
        case XKey.home:
            let l = layout.lines[layout.index(of: doc.cursor)]
            doc.setCursor(ctrl ? 0 : l.start, extendSelection: shift); desiredCol = 0; ensureCursorVisible(); return
        case XKey.end:
            let l = layout.lines[layout.index(of: doc.cursor)]
            doc.setCursor(ctrl ? doc.count : (l.soft ? max(l.start, l.end - 1) : l.end), extendSelection: shift)
            desiredCol = layout.column(of: doc.cursor); ensureCursorVisible(); return
        case XKey.insert where shift: perform("paste", time: k.time); return
        case XKey.insert where ctrl: perform("copy", time: k.time); return
        case XKey.insert: perform("overstrike"); return
        case XKey.delete where shift: perform("cut", time: k.time); return
        case XKey.f3: perform("findnext"); return
        case XKey.backSpace: doc.deleteBackward()
        case XKey.delete: doc.deleteForward()
        case XKey.enter, XKey.keypadEnter: doc.insert("\n")
        case XKey.tab: doc.insert("\t")
        default:
            guard let typed else { return }
            doc.insert(typed)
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
}
