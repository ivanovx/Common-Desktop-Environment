import CDEGeometry
import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

extension FileView {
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
                scene.invalidate()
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
            if contentRect.contains(x: x, y: y), x < treeWidth {
                treeScroll = max(0, treeScroll + delta)
            } else {
                scroll += delta
                clampScroll()
            }
            needsRedraw = true
            return
        }
        if let rename, renameRect(rename.name, rename.editor)?.contains(x: x, y: y) == true { return }
        commitRename()
        if locationEditing, !locationRect.contains(x: x, y: y) { locationEditing = false; needsRedraw = true }
        if e.button == 3 { return openContextMenu(e) }
        guard e.button == 1 else { return }

        if let menu = menuButtons.first(where: { $0.rect.contains(x: x, y: y) }) {
            openMenu(menu, rootX: Int(e.x_root) - x, rootY: Int(e.y_root) - y, time: e.time)
            return
        }
        if let b = buttons.first(where: { $0.rect.contains(x: x, y: y) }) { perform(b.id, time: e.time); return }
        if locationRect.contains(x: x, y: y) {
            if !locationEditing {
                location = TextEditor(currentPath)
                location.selectAll()
                locationEditing = true
            }
            needsRedraw = true
            return
        }
        if showAllRect.contains(x: x, y: y) {
            perform("hidden")
            return
        }
        if let row = treeButtons.first(where: { $0.rect.contains(x: x, y: y) }) {
            if let twisty = row.twisty, twisty.contains(x: x, y: y), row.current {
                treeExpanded.toggle()
                needsRedraw = true
            } else {
                navigate(to: row.path)
            }
            return
        }

        let control = e.state & XModifierMask.control != 0
        guard let idx = itemIndex(atX: x, y: y) else {
            lastClick = nil
            if filePaneRect.contains(x: x, y: y) {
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
        } else if e.state & XModifierMask.shift != 0, let a = anchor, entries.indices.contains(a) {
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
            selected = base.union(items(in: band).map { entries[$0].name }.filter { $0 != ".." })
            needsRedraw = true
        case nil:
            break
        }
    }

    private func onRelease(_ e: XButtonEvent) {
        if case .item(let index, _, _, let wasSelected) = press, entries.indices.contains(index) {
            let name = entries[index].name
            if e.state & XModifierMask.control == 0 { selected = [name] } else if wasSelected { selected.remove(name) }
        }
        press = nil
        needsRedraw = true
    }

    func bandRect(_ x: Int, _ y: Int) -> PixelRect {
        PixelRect(x: min(x, pointer.x), y: min(y, pointer.y), width: abs(x - pointer.x) + 1, height: abs(y - pointer.y) + 1)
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
        if let row = treeButtons.first(where: { $0.rect.contains(x: x, y: y) }) { return (row.path, nil) }
        guard filePaneRect.contains(x: x, y: y) else { return nil }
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
            switch location.handle(key, context.textClipboard, paste: { [weak self] in
                guard let self, locationEditing else { return }
                location.insert($0)
                needsRedraw = true
            }) {
            case .editing: break
            case .commit:
                locationEditing = false
                navigate(to: location.text)
            case .cancel: locationEditing = false
            }
            return
        }
        if var current = rename {
            switch current.editor.handle(key, context.textClipboard, paste: { [weak self] in
                guard let self, var current = rename else { return }
                current.editor.insert($0)
                rename = current
                needsRedraw = true
            }) {
            case .editing: rename = current
            case .commit: commitRename()
            case .cancel: rename = nil
            }
            return
        }
        switch key.symbol {
        case XKey.backSpace: goUp()
        case XKey.enter where key.alt: perform("properties")
        case XKey.enter:
            if let entry = selectedEntries.first ?? entries.first(where: { selected.contains($0.name) }) { open(entry) }
        case XKey.delete where key.shift: actions.deleteForever(selectedPaths)
        case XKey.delete: perform("delete")
        case XKey.f2: perform("rename")
        case XKey.f5: perform("reread")
        case XKey.escape: selected = []
        case XKey.left: step(-1, key)
        case XKey.right: step(1, key)
        case XKey.up: step(-columns, key)
        case XKey.down: step(columns, key)
        case XKey.home: step(-entries.count, key)
        case XKey.end: step(entries.count, key)
        case XKey.pageUp: scroll -= contentRect.height; clampScroll()
        case XKey.pageDown: scroll += contentRect.height; clampScroll()
        case XKey.menu, XKey.f10 where key.shift: openKeyboardMenu(key.time)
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
}
