import CX11
import MotifX11
import DtPadCore
import Foundation

extension PadView {
    // MARK: - Събития

    func handle(_ ev: inout XEvent) {
        DisplayScale.toLogical(&ev)
        switch ev.type {
        case XConst.expose:
            // The back buffer still has the pixels.
            let e = ev.xexpose
            if !needsRedraw { canvas.present([Rect(x: Int(e.x), y: Int(e.y), width: Int(e.width), height: Int(e.height))]) }
        case XConst.configureNotify:
            let w = Int(ev.xconfigure.width), h = Int(ev.xconfigure.height)
            if w != width || h != height {
                width = w; height = h
                canvas.resizeBuffer(width: w, height: h)
                scene.invalidate()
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
}
