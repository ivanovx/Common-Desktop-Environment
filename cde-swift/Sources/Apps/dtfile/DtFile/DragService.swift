import CCairo
import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifGraphics
import MotifTheme
import MotifX11

/// A window that files can be dropped on.
protocol FileDropTarget: AnyObject {
    /// The pointer moved during a drag; the mode that a drop here would
    /// use, or nil when nothing can be dropped here.
    func dragMoved(rootX: Int, rootY: Int, mode: FileTransfer.Mode, isLocal: Bool) -> FileTransfer.Mode?
    func dragLeft()
    func dropped(_ paths: [String], mode: FileTransfer.Mode, rootX: Int, rootY: Int, isLocal: Bool)
}

/// XDND version 5, both sides. Drops within one window use the same
/// messages as drops between programs, so there is a single code path.
final class DragService {
    private struct Outgoing {
        let label: ControlWindow
        var target: Window = 0
        var accepted = false
        /// XdndPosition sent, XdndStatus not yet received.
        var waiting = false
        var pending: (x: Int, y: Int, mode: FileTransfer.Mode, time: Time)?
        var releasedAt: Time?
        var timer: Int?
    }

    private struct Incoming {
        let source: Window
        let target: Window
        var acceptable: Bool
        var mode: FileTransfer.Mode?
        var x = 0
        var y = 0
    }

    private final class WeakTarget {
        weak var value: FileDropTarget?
        init(_ value: FileDropTarget) { self.value = value }
    }

    private unowned let context: AppContext
    private var targets: [Window: WeakTarget] = [:]
    private var outgoing: Outgoing?
    private var incoming: Incoming?
    private lazy var dropCursor = XCreateFontCursor(context.display, 60) // XC_hand2
    private lazy var refuseCursor = XCreateFontCursor(context.display, 0) // XC_X_cursor

    init(context: AppContext) {
        self.context = context
        context.iconsChanged.append { [weak self] in self?.outgoing?.label.redraw() }
    }

    func register(_ window: Window, _ target: FileDropTarget) {
        targets[window] = WeakTarget(target)
        context.properties.writeLongs([5], to: window, property: context.atom("XdndAware"),
                                      type: XPredefinedAtom.atom)
    }

    // MARK: Source

    /// Starts dragging `paths`; call from a motion event with button 1 down.
    func begin(_ paths: [String], icon: String, from window: Window, rootX: Int, rootY: Int, time: Time) {
        guard outgoing == nil, !paths.isEmpty else { return }
        let display = context.display
        guard XGrabPointer(display, window, 0, Self.grabMask, 1, 1, 0, refuseCursor, time) == 0 else { return }
        _ = XGrabKeyboard(display, window, 0, 1, 1, time)
        let helper = context.clipboard.window
        context.clipboard.dragged = FileClipboard(paths: paths, move: false)
        XSetSelectionOwner(display, context.atom("XdndSelection"), helper, time)
        context.properties.writeAtoms([FileClipboard.uriListTarget, "text/plain"].map(context.atom), to: helper,
                                      property: context.atom("XdndTypeList"))
        outgoing = Outgoing(label: makeLabel(paths, icon: icon, x: rootX, y: rootY))
        update(rootX: rootX, rootY: rootY, state: 0, time: time)
    }

    private static let grabMask = UInt32(XEventMask.buttonRelease | XEventMask.pointerMotion)

    private func makeLabel(_ paths: [String], icon: String, x: Int, y: Int) -> ControlWindow {
        let text = paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count) items"
        let label = ControlWindow(blitter: context.blitter, parent: context.root, x: x + 14, y: y + 14,
                                  width: min(220, 46 + text.count * 7), height: 30, eventMask: 0,
                                  router: context.router)
        label.paint = { [unowned context, unowned label] cairo in
            let area = PixelRect(x: 0, y: 0, width: label.width, height: label.height)
            CairoDrawing.fill(cairo, area, RGBColor(hex: 0xFFFFFF))
            CairoDrawing.setSource(cairo, RGBColor(hex: 0x0855DD))
            cairo_set_line_width(cairo, 1)
            cairo_rectangle(cairo, 0.5, 0.5, Double(area.width - 1), Double(area.height - 1))
            cairo_stroke(cairo)
            if let image = context.icon(icon, size: 24) {
                cairo_set_source_surface(cairo, image, 4, 3)
                cairo_paint(cairo)
            }
            Controls.label(cairo, text, x: 34, y: 19, size: 12)
        }
        label.show()
        label.commit()
        return label
    }

    private func mode(for state: UInt32) -> FileTransfer.Mode {
        guard state & Keys.controlMask != 0 else { return .move }
        return state & Keys.shiftMask != 0 ? .link : .copy
    }

    private func update(rootX: Int, rootY: Int, state: UInt32, time: Time) {
        guard var drag = outgoing else { return }
        drag.label.move(x: rootX + 14, y: rootY + 14)
        let target = dropWindow(x: rootX, y: rootY)
        if target != drag.target {
            if drag.target != 0 { send("XdndLeave", to: drag.target) }
            drag.target = target
            drag.accepted = false
            drag.waiting = false
            if target != 0 {
                send("XdndEnter", to: target, 5 << 24, Int(context.atom(FileClipboard.uriListTarget)),
                     Int(context.atom("text/plain")))
            }
        }
        drag.pending = target == 0 ? nil : (rootX, rootY, mode(for: state), time)
        outgoing = drag
        showCursor()
        sendPosition()
    }

    /// One position at a time: a slow target is not flooded.
    private func sendPosition() {
        guard var drag = outgoing, !drag.waiting, let next = drag.pending else { return }
        drag.pending = nil
        drag.waiting = true
        outgoing = drag
        send("XdndPosition", to: drag.target, 0, DisplayScale.physical(next.x) << 16 | DisplayScale.physical(next.y), Int(next.time), Int(action(next.mode)))
    }

    private func handleStatus(_ message: XClientMessageEvent) {
        guard var drag = outgoing, Window(message.data.l.0) == drag.target else { return }
        drag.waiting = false
        drag.accepted = message.data.l.1 & 1 != 0
        outgoing = drag
        if drag.pending != nil { return sendPosition() }
        if drag.releasedAt != nil { complete() } else { showCursor() }
    }

    private func showCursor() {
        guard let drag = outgoing, drag.releasedAt == nil else { return }
        XChangeActivePointerGrab(context.display, Self.grabMask, drag.accepted ? dropCursor : refuseCursor, 0)
    }

    private func release(time: Time) {
        guard var drag = outgoing else { return }
        drag.releasedAt = time
        endGrab(drag)
        // The target still has to answer for the last position.
        let answered = !drag.waiting && drag.pending == nil
        if !answered { drag.timer = context.after(3) { [weak self] in self?.cancel() } }
        outgoing = drag
        if answered { complete() }
    }

    private func complete() {
        guard let drag = outgoing else { return }
        context.cancelTimer(drag.timer)
        outgoing = nil
        guard drag.target != 0 else { return }
        if drag.accepted {
            send("XdndDrop", to: drag.target, 0, Int(drag.releasedAt ?? 0))
        } else {
            send("XdndLeave", to: drag.target)
        }
    }

    private func cancel() {
        guard let drag = outgoing else { return }
        context.cancelTimer(drag.timer)
        if drag.target != 0 { send("XdndLeave", to: drag.target) }
        endGrab(drag)
        outgoing = nil
    }

    private func endGrab(_ drag: Outgoing) {
        drag.label.destroy()
        XUngrabPointer(context.display, 0)
        XUngrabKeyboard(context.display, 0)
    }

    /// The innermost window under the pointer that understands XDND.
    private func dropWindow(x: Int, y: Int) -> Window {
        var current = context.root
        while true {
            var localX: Int32 = 0, localY: Int32 = 0
            var child: Window = 0
            guard XTranslateCoordinates(context.display, context.root, current, Int32(DisplayScale.physical(x)),
                                        Int32(DisplayScale.physical(y)), &localX,
                                        &localY, &child) != 0, child != 0 else { return 0 }
            current = child
            if !context.properties.readLongs(from: current, property: context.atom("XdndAware"),
                                             type: XPredefinedAtom.atom, limit: 1).isEmpty { return current }
        }
    }

    // MARK: Target

    private func receiver(_ window: Window) -> FileDropTarget? { targets[window]?.value }

    private func enter(_ message: XClientMessageEvent) {
        let source = Window(message.data.l.0)
        var types = [message.data.l.2, message.data.l.3, message.data.l.4].map { Atom($0) }
        if message.data.l.1 & 1 != 0 {
            types = context.properties.readAtoms(from: source, property: context.atom("XdndTypeList"), limit: 256)
        }
        incoming = Incoming(source: source, target: message.window,
                            acceptable: types.contains(context.atom(FileClipboard.uriListTarget)))
    }

    private func position(_ message: XClientMessageEvent) {
        guard var drag = incoming, drag.source == Window(message.data.l.0) else { return }
        drag.x = DisplayScale.logical(message.data.l.2 >> 16 & 0xFFFF)
        drag.y = DisplayScale.logical(message.data.l.2 & 0xFFFF)
        drag.mode = drag.acceptable
            ? receiver(drag.target)?.dragMoved(rootX: drag.x, rootY: drag.y, mode: mode(of: Atom(message.data.l.4)),
                                               isLocal: drag.source == context.clipboard.window)
            : nil
        incoming = drag
        send("XdndStatus", to: drag.source, from: drag.target, drag.mode == nil ? 2 : 3, 0, 0,
             drag.mode.map { Int(action($0)) } ?? 0)
    }

    private func drop(_ message: XClientMessageEvent) {
        guard let drag = incoming, drag.source == Window(message.data.l.0) else { return }
        incoming = nil
        guard let mode = drag.mode, let receiver = receiver(drag.target) else {
            return send("XdndFinished", to: drag.source, from: drag.target)
        }
        let isLocal = drag.source == context.clipboard.window
        context.clipboard.request(context.atom("XdndSelection"), time: Time(message.data.l.2)) { [weak self] files in
            guard let self else { return }
            send("XdndFinished", to: drag.source, from: drag.target, files == nil ? 0 : 1, Int(action(mode)))
            receiver.dragLeft()
            if let files { receiver.dropped(files.paths, mode: mode, rootX: drag.x, rootY: drag.y, isLocal: isLocal) }
        }
    }

    // MARK: Events

    func handle(_ event: inout XEvent) -> Bool {
        if event.type == XEventKind.clientMessage { return handleMessage(event.xclient) }
        guard let drag = outgoing, drag.releasedAt == nil else { return false }
        switch event.type {
        case XEventKind.motionNotify:
            update(rootX: Int(event.xmotion.x_root), rootY: Int(event.xmotion.y_root), state: event.xmotion.state,
                   time: event.xmotion.time)
        case XEventKind.buttonRelease where event.xbutton.button == 1:
            update(rootX: Int(event.xbutton.x_root), rootY: Int(event.xbutton.y_root), state: event.xbutton.state,
                   time: event.xbutton.time)
            release(time: event.xbutton.time)
        case XEventKind.keyPress:
            if XLookupKeysym(&event.xkey, 0) == Keys.escape { cancel() }
        case XEventKind.buttonPress, XEventKind.buttonRelease, XEventKind.keyRelease:
            break
        default:
            return false
        }
        return true
    }

    private func handleMessage(_ message: XClientMessageEvent) -> Bool {
        switch message.message_type {
        case context.atom("XdndEnter"): enter(message)
        case context.atom("XdndPosition"): position(message)
        case context.atom("XdndLeave"):
            if let drag = incoming { receiver(drag.target)?.dragLeft() }
            incoming = nil
        case context.atom("XdndDrop"): drop(message)
        case context.atom("XdndStatus"): handleStatus(message)
        case context.atom("XdndFinished"): break
        default: return false
        }
        return true
    }

    private func action(_ mode: FileTransfer.Mode) -> Atom {
        switch mode {
        case .copy: return context.atom("XdndActionCopy")
        case .move: return context.atom("XdndActionMove")
        case .link: return context.atom("XdndActionLink")
        }
    }

    private func mode(of action: Atom) -> FileTransfer.Mode {
        action == context.atom("XdndActionMove") ? .move : action == context.atom("XdndActionLink") ? .link : .copy
    }

    private func send(_ type: String, to window: Window, from sender: Window? = nil,
                      _ first: Int = 0, _ second: Int = 0, _ third: Int = 0, _ fourth: Int = 0) {
        context.properties.sendClientMessage(
            to: window, window: window, type: context.atom(type),
            data: (Int(sender ?? context.clipboard.window), first, second, third, fourth)
        )
    }
}
