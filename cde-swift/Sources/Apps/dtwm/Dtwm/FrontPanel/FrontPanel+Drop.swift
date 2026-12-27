import CCairo
import CX11
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
import DtPanelCore
import DtwmCore
import Foundation
import MotifTheme

extension FrontPanel {
    func handleClientMessage(_ event: XClientMessageEvent) -> Bool {
        guard event.window == window else { return false }
        if event.message_type == xdndEnter {
            dropSource = Window(event.data.l.0)
            dropTarget = nil
            dropAccepted = offeredTypes(in: event).contains(uriList)
            return true
        }
        if event.message_type == xdndPosition {
            let source = Window(event.data.l.0)
            guard source == dropSource else { return true }
            let packed = UInt64(bitPattern: Int64(event.data.l.2))
            let rootX = DisplayScale.logical(Int(Int16(truncatingIfNeeded: packed >> 16)))
            let rootY = DisplayScale.logical(Int(Int16(truncatingIfNeeded: packed & 0xFFFF)))
            let panelY = DisplayScale.screenHeight(display, screen) - height
            let target = buttons.first(where: {
                rootX >= $0.x && rootX < $0.x + $0.width
                    && rootY >= panelY + 7 && rootY < panelY + height - 7
            })?.controlSpec
            dropTarget = target?.dropAction == nil ? nil : target
            let requestedAction = Atom(event.data.l.4)
            dropAccepted = dropAccepted && dropTarget != nil
                && (requestedAction == 0 || requestedAction == actionCopy)
            sendXdndStatus(to: source, accepted: dropAccepted)
            return true
        }
        if event.message_type == xdndLeave {
            resetDrop()
            return true
        }
        if event.message_type == xdndDrop {
            let source = Window(event.data.l.0)
            guard source == dropSource, dropAccepted, dropTarget != nil else {
                sendXdndFinished(to: source, success: false)
                resetDrop()
                return true
            }
            XConvertSelection(
                display, xdndSelection, uriList, xdndSelection, window,
                Time(truncatingIfNeeded: event.data.l.2)
            )
            return true
        }
        return false
    }

    func handleSelectionNotify(_ event: XSelectionEvent) -> String? {
        guard event.requestor == window, event.selection == xdndSelection else { return nil }
        defer { resetDrop() }
        var command: String?
        if event.property != 0, let control = dropTarget,
           let files = readDroppedFiles(property: event.property) {
            command = controller.dropCommand(for: control, files: files)
        }
        sendXdndFinished(to: dropSource, success: command != nil)
        return command
    }

    private func offeredTypes(in event: XClientMessageEvent) -> [Atom] {
        if event.data.l.1 & 1 != 0 {
            return readAtoms(window: Window(event.data.l.0), property: xdndTypeList)
        }
        return [event.data.l.2, event.data.l.3, event.data.l.4].map { Atom($0) }
    }

    private func readAtoms(window source: Window, property: Atom) -> [Atom] {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, source, property, 0, 4096, 0, Atom(4),
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, format == 32, let data else { return [] }
        return data.withMemoryRebound(to: Int.self, capacity: Int(count)) { values in
            (0..<Int(count)).map { Atom(values[$0]) }
        }
    }

    private func readDroppedFiles(property: Atom) -> [String]? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, 1 << 20, 1, Atom(0),
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        XDeleteProperty(display, window, property)
        guard status == 0, type == uriList, format == 8, let data else { return nil }
        let text = String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        let files = text.split(whereSeparator: \.isNewline).compactMap { raw -> String? in
            let line = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"),
                  let url = URL(string: line), url.isFileURL else { return nil }
            return url.path
        }
        return files.isEmpty ? nil : files
    }

    private func sendXdndStatus(to source: Window, accepted: Bool) {
        var message = XEvent()
        message.xclient.type = 33
        message.xclient.display = display
        message.xclient.window = source
        message.xclient.message_type = xdndStatus
        message.xclient.format = 32
        message.xclient.data.l.0 = Int(window)
        message.xclient.data.l.1 = accepted ? 1 : 0
        message.xclient.data.l.2 = 0
        message.xclient.data.l.3 = 0
        message.xclient.data.l.4 = accepted ? Int(actionCopy) : 0
        XSendEvent(display, source, 0, 0, &message)
        XFlush(display)
    }

    private func sendXdndFinished(to source: Window, success: Bool) {
        guard source != 0 else { return }
        var message = XEvent()
        message.xclient.type = 33
        message.xclient.display = display
        message.xclient.window = source
        message.xclient.message_type = xdndFinished
        message.xclient.format = 32
        message.xclient.data.l.0 = Int(window)
        message.xclient.data.l.1 = success ? 1 : 0
        message.xclient.data.l.2 = success ? Int(actionCopy) : 0
        XSendEvent(display, source, 0, 0, &message)
        XFlush(display)
    }

    private func resetDrop() {
        dropSource = 0
        dropTarget = nil
        dropAccepted = false
    }
}
