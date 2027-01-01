import DesktopModel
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

extension DesktopView {
    // MARK: Events

    func handle(_ event: inout XEvent) -> Bool {
        if event.xany.window == context.root { return handleRoot(event) }
        switch event.type {
        case XEventKind.expose:
            return surface.handle(&event)
        case XEventKind.buttonPress:
            buttonPressed(&event)
        case XEventKind.motionNotify:
            moved(event.xmotion)
        case XEventKind.buttonRelease where event.xbutton.button == 1:
            released(event.xbutton)
        case XEventKind.keyPress:
            key(KeyStroke(&event))
        case XEventKind.focusIn, XEventKind.focusOut:
            // Grabs (menus, window switching) do not count.
            guard event.xfocus.mode == 0 else { break }
            hasFocus = event.type == XEventKind.focusIn
            if !hasFocus { commitRename() }
            if let focused { invalidate([focused]) }
        case XEventKind.selectionClear, XEventKind.clientMessage where context.isDeleteRequest(event):
            context.stopped = true
        default:
            return false
        }
        return true
    }

    private func handleRoot(_ event: XEvent) -> Bool {
        switch event.type {
        case XEventKind.propertyNotify where event.xproperty.atom == context.atom("_NET_WORKAREA"):
            updateWorkarea()
        case XEventKind.configureNotify where event.xconfigure.window == context.root:
            let width = Int(event.xconfigure.width), height = Int(event.xconfigure.height)
            guard width != surface.width || height != surface.height else { break }
            context.screenResized(width: width, height: height)
            surface.resize(width: width, height: height)
            updateWorkarea()
            loadBackground()
        default:
            return false
        }
        return true
    }

    private func buttonPressed(_ event: inout XEvent) {
        let button = event.xbutton
        let x = Int(button.x), y = Int(button.y)
        pointer = (x, y)
        if let rename, renameRect(rename.id, rename.editor).contains(x: x, y: y) { return }
        commitRename()
        arrival = nil
        XSetInputFocus(context.display, surface.window, 1, button.time)
        let control = button.state & XModifierMask.control != 0
        let hit = item(x: x, y: y)
        switch button.button {
        case 1:
            guard let hit else {
                lastClick = nil
                let base = control ? selected : []
                select(base)
                press = .band(x: x, y: y, base: base)
                return
            }
            if control || button.state & XModifierMask.shift != 0 {
                let was = selected.contains(hit.id)
                select(selected.union([hit.id]))
                press = .item(id: hit.id, x: x, y: y, wasSelected: was)
                lastClick = nil
            } else {
                if !selected.contains(hit.id) { select([hit.id]) }
                press = .item(id: hit.id, x: x, y: y, wasSelected: false)
                if let last = lastClick, last.id == hit.id, button.time &- last.time < 400 {
                    lastClick = nil
                    press = nil
                    select([hit.id])
                    open([hit])
                    return
                }
                lastClick = (hit.id, button.time)
            }
            focused = hit.id
        case 3:
            if hit == nil, control {
                // Ctrl: the window manager's own root menu, which this
                // window would otherwise hide.
                return forwardToRoot(&event)
            }
            if let hit {
                if !selected.contains(hit.id) { select([hit.id]) }
                focused = hit.id
            } else {
                select([])
            }
            openMenu(x: Int(button.x_root), y: Int(button.y_root), on: hit, time: button.time)
        case 2:
            forwardToRoot(&event)
        default:
            break
        }
    }

    private func forwardToRoot(_ event: inout XEvent) {
        // The press grabbed the pointer for this window; the menu needs it.
        XUngrabPointer(context.display, event.xbutton.time)
        event.xbutton.window = context.root
        event.xbutton.subwindow = 0
        event.xbutton.state = 0 // the binding is for the plain button
        XSendEvent(context.display, context.root, 0, XEventMask.buttonPress, &event)
    }

    private func moved(_ motion: XMotionEvent) {
        let x = Int(motion.x), y = Int(motion.y)
        switch press {
        case .item(let id, let startX, let startY, _):
            guard abs(x - startX) > 5 || abs(y - startY) > 5 else { return }
            lastClick = nil
            pointer = (x, y)
            if !items.contains(where: { !$0.isFile && selected.contains($0.id) }) {
                dragStart = cell(x: startX, y: startY)
                press = nil
                let icon = items.first { $0.id == id }?.icon ?? "text-x-generic"
                context.drag.begin(selectedPaths, icon: icon, from: surface.window, rootX: Int(motion.x_root),
                                   rootY: Int(motion.y_root), time: motion.time)
            } else {
                press = .arrange(x: startX, y: startY)
                surface.invalidate()
            }
        case .band(let startX, let startY, let base):
            surface.invalidate(bandRect(startX, startY))
            pointer = (x, y)
            let band = bandRect(startX, startY)
            surface.invalidate(band)
            select(base.union(items.filter { !iconRect(rect($0.id)).intersection(band).isEmpty }.map(\.id)))
        case .arrange:
            pointer = (x, y)
            surface.invalidate()
        case nil:
            break
        }
    }

    private func released(_ event: XButtonEvent) {
        pointer = (Int(event.x), Int(event.y))
        switch press {
        case .item(let id, _, _, let wasSelected):
            if event.state & (XModifierMask.control | XModifierMask.shift) != 0 {
                if wasSelected { select(selected.subtracting([id])) }
            } else {
                select([id]) // a plain click on one of several icons
            }
        case .band(let x, let y, _):
            surface.invalidate(bandRect(x, y))
        case .arrange(let x, let y):
            press = nil
            moveSelected(from: cell(x: x, y: y), to: cell(x: pointer.x, y: pointer.y))
        case nil:
            break
        }
        press = nil
    }

    private func moveSelected(from: Cell, to: Cell) {
        layout.move(items.map(\.id).filter(selected.contains), columns: to.column - from.column,
                    rows: to.row - from.row)
        saveLayout()
        surface.invalidate()
    }

    // MARK: Keyboard

    func key(_ key: KeyStroke) {
        if rename != nil { return editName(key) }
        arrival = nil
        switch key.symbol {
        case XKey.enter where key.alt: showProperties()
        case XKey.enter: open(items.filter { selected.contains($0.id) })
        case XKey.left: step(-1, 0, key)
        case XKey.right: step(1, 0, key)
        case XKey.up: step(0, -1, key)
        case XKey.down: step(0, 1, key)
        case XKey.delete where key.shift: actions.deleteForever(selectedPaths)
        case XKey.delete: actions.moveToTrash(selectedPaths)
        case XKey.f2: if let entry = selectedEntries.first { startRename(entry.path) }
        case XKey.f5: refresh()
        case XKey.escape: select([])
        case XKey.menu, XKey.f10 where key.shift: openKeyboardMenu(key.time)
        case 0x61 where key.control: select(Set(items.map(\.id)))
        case 0x63 where key.control: actions.copy(selectedPaths, cut: false, time: key.time)
        case 0x78 where key.control: actions.copy(selectedPaths, cut: true, time: key.time)
        case 0x76 where key.control: actions.paste(into: directory, time: key.time)
        default: if let text = key.text { find(text, time: key.time) }
        }
    }

    private func step(_ columns: Int, _ rows: Int, _ key: KeyStroke) {
        let next = focused.flatMap { layout.neighbour(of: $0, columns: columns, rows: rows) ?? $0 } ?? items.first?.id
        guard let next else { return }
        focus(next, extending: key.shift)
    }

    private func focus(_ id: String, extending: Bool = false) {
        if let focused { invalidate([focused]) }
        focused = id
        select(extending ? selected.union([id]) : [id])
    }

    /// Typing jumps to the icon whose name starts so.
    private func find(_ text: String, time: Time) {
        typed = (time &- typed.time < 1000 ? typed.text + text : text, time)
        let prefix = typed.text.lowercased()
        if let item = items.first(where: { $0.title.lowercased().hasPrefix(prefix) }) { focus(item.id) }
    }

    // MARK: Drag and drop

    func dragMoved(rootX: Int, rootY: Int, mode: FileTransfer.Mode, isLocal: Bool) -> FileTransfer.Mode? {
        var target = item(x: rootX, y: rootY)
        if isLocal, let id = target?.id, selected.contains(id) { target = nil } // onto itself
        var result: FileTransfer.Mode? = mode
        if let item = target {
            if item.id == Self.trashID {
                result = .move
            } else if item.id != Self.homeID, item.entry?.isDirectory != true {
                target = nil // a plain file: the drop goes to the desktop
            }
        }
        if target == nil, access(directory, W_OK) != 0 { result = nil }
        highlight(target?.id)
        return result
    }

    func dragLeft() { highlight(nil) }

    private func highlight(_ id: String?) {
        guard id != dropHighlight else { return }
        invalidate([dropHighlight, id].compactMap { $0 })
        dropHighlight = id
    }

    func dropped(_ paths: [String], mode: FileTransfer.Mode, rootX: Int, rootY: Int, isLocal: Bool) {
        let target = item(x: rootX, y: rootY)
        let onSelection = isLocal && target.map { selected.contains($0.id) } == true
        if let target, !onSelection {
            switch target.id {
            case Self.trashID: return actions.moveToTrash(paths)
            case Self.homeID: return actions.transfer(paths, into: actions.home, mode: mode)
            default:
                if let entry = target.entry, entry.isDirectory {
                    return actions.transfer(paths, into: entry.path, mode: mode)
                }
            }
        }
        let cell = cell(x: rootX, y: rootY)
        if isLocal, mode == .move {
            if let dragStart { moveSelected(from: dragStart, to: cell) }
            return
        }
        arrival = cell
        actions.transfer(paths, into: directory, mode: mode)
    }
}
