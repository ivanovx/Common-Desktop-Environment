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
            return props.readAtoms(from: Window(event.data.l.0), property: xdndTypeList, limit: 4096)
        }
        return [event.data.l.2, event.data.l.3, event.data.l.4].map { Atom($0) }
    }

    private func readDroppedFiles(property: Atom) -> [String]? {
        let value = props.read(from: window, property: property, limit: 1 << 20)
        XDeleteProperty(display, window, property)
        guard let value, value.type == uriList, let bytes = value.bytes else { return nil }
        let text = String(decoding: bytes, as: UTF8.self)
        let files = text.split(whereSeparator: \.isNewline).compactMap { raw -> String? in
            let line = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"),
                  let url = URL(string: line), url.isFileURL else { return nil }
            return url.path
        }
        return files.isEmpty ? nil : files
    }

    private func sendXdndStatus(to source: Window, accepted: Bool) {
        props.sendClientMessage(to: source, window: source, type: xdndStatus,
                                data: (Int(window), accepted ? 1 : 0, 0, 0, accepted ? Int(actionCopy) : 0))
        XFlush(display)
    }

    private func sendXdndFinished(to source: Window, success: Bool) {
        guard source != 0 else { return }
        props.sendClientMessage(to: source, window: source, type: xdndFinished,
                                data: (Int(window), success ? 1 : 0, success ? Int(actionCopy) : 0, 0, 0))
        XFlush(display)
    }

    private func resetDrop() {
        dropSource = 0
        dropTarget = nil
        dropAccepted = false
    }
}
