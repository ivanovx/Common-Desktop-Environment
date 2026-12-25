import CX11
import DtFileCore
import Foundation
import MotifX11

/// Files on the X CLIPBOARD, so copy and paste work between the desktop,
/// every file manager window and other programs.
final class ClipboardService {
    private unowned let context: AppContext
    /// Owner of the selections and receiver of their data; never mapped.
    let window: Window
    /// What this process has on the clipboard.
    private(set) var owned: FileClipboard?
    /// What is being dragged, served through XdndSelection.
    var dragged: FileClipboard?
    /// The clipboard changed hands or was emptied (cut icons are dimmed).
    var changed: [() -> Void] = []

    private var ownedSince: Time = 0
    private var conversion: (selection: Atom, targets: [String], time: Time, timer: Int,
                             completion: (FileClipboard?) -> Void)?

    init(context: AppContext) {
        self.context = context
        window = XCreateSimpleWindow(context.display, context.root, -10, -10, 1, 1, 0, 0, 0)
    }

    private var clipboard: Atom { context.atom("CLIPBOARD") }

    /// Something can perhaps be pasted.
    var hasContent: Bool { XGetSelectionOwner(context.display, clipboard) != 0 }

    func isCut(_ path: String) -> Bool { owned.map { $0.move && $0.paths.contains(path) } ?? false }

    func put(_ files: FileClipboard, time: Time) {
        XSetSelectionOwner(context.display, clipboard, window, time)
        guard XGetSelectionOwner(context.display, clipboard) == window else { return }
        owned = files
        ownedSince = time
        changed.forEach { $0() }
    }

    /// The clipboard's files; nil when there are none.
    func get(time: Time, completion: @escaping (FileClipboard?) -> Void) {
        if let owned { return completion(owned) }
        request(clipboard, time: time, completion: completion)
    }

    /// After pasting cut files there is nothing left to paste.
    func clear(time: Time) {
        XSetSelectionOwner(context.display, clipboard, 0, time)
        guard owned != nil else { return }
        owned = nil
        changed.forEach { $0() }
    }

    func request(_ selection: Atom, time: Time, completion: @escaping (FileClipboard?) -> Void) {
        finish(nil)
        let timer = context.after(4) { [weak self] in self?.finish(nil) }
        conversion = (selection, [FileClipboard.gnomeTarget, FileClipboard.uriListTarget], time, timer, completion)
        convertNext()
    }

    private func convertNext() {
        guard var current = conversion else { return }
        guard !current.targets.isEmpty else { return finish(nil) }
        let target = current.targets.removeFirst()
        conversion = current
        XConvertSelection(context.display, current.selection, context.atom(target),
                          context.atom("_DT_FILE_TRANSFER"), window, current.time)
    }

    private func finish(_ files: FileClipboard?) {
        guard let current = conversion else { return }
        conversion = nil
        context.cancelTimer(current.timer)
        current.completion(files)
    }

    func handle(_ event: inout XEvent) -> Bool {
        switch event.type {
        case XEventKind.selectionRequest:
            serve(event.xselectionrequest)
        case XEventKind.selectionNotify where event.xselection.requestor == window:
            receive(event.xselection)
        case XEventKind.selectionClear where event.xselectionclear.window == window:
            if event.xselectionclear.selection == clipboard, owned != nil {
                owned = nil
                changed.forEach { $0() }
            }
        default:
            return false
        }
        return true
    }

    private func receive(_ event: XSelectionEvent) {
        guard let current = conversion, event.selection == current.selection else { return }
        guard event.property != 0 else { return convertNext() }
        defer { XDeleteProperty(context.display, window, event.property) }
        guard let target = context.atomName(event.target),
              let bytes = context.properties.readBytes(from: window, property: event.property, limit: 4_000_000),
              let files = FileClipboard.parse(target: target, bytes: bytes) else { return convertNext() }
        finish(files)
    }

    private func serve(_ request: XSelectionRequestEvent) {
        let files = request.selection == clipboard ? owned
            : request.selection == context.atom("XdndSelection") ? dragged : nil
        // Obsolete clients leave the property empty and mean the target.
        let property = request.property != 0 ? request.property : request.target
        var delivered = false
        if let files {
            if request.target == context.atom("TARGETS") {
                let targets = ["TARGETS", "TIMESTAMP"] + FileClipboard.targets
                context.properties.writeAtoms(targets.map(context.atom), to: request.requestor, property: property)
                delivered = true
            } else if request.target == context.atom("TIMESTAMP") {
                context.properties.writeLongs([Int(ownedSince)], to: request.requestor, property: property,
                                              type: context.atom("INTEGER"))
                delivered = true
            } else if let name = context.atomName(request.target), let bytes = files.data(for: name) {
                XChangeProperty(context.display, request.requestor, property, request.target, 8, 0, bytes,
                                Int32(bytes.count))
                delivered = true
            }
        }
        var reply = XEvent()
        reply.xselection.type = XEventKind.selectionNotify
        reply.xselection.display = context.display
        reply.xselection.requestor = request.requestor
        reply.xselection.selection = request.selection
        reply.xselection.target = request.target
        reply.xselection.property = delivered ? property : 0
        reply.xselection.time = request.time
        XSendEvent(context.display, request.requestor, 0, 0, &reply)
    }
}
