import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// _MOTIF_WM_*_COMMAND client command protocol.
extension WindowManager {
    func commandAtom(_ atom: Atom) -> Atom? {
        [
            known.motifWmDefineCommand,
            known.motifWmIncludeCommand,
            known.motifWmRemoveCommand,
            known.motifWmEnableCommand,
            known.motifWmDisableCommand,
            known.motifWmRenameCommand,
            known.motifWmInvokeCommand,
            known.motifWmRequestCommand,
        ].contains(atom) ? atom : nil
    }

    func processClientCommandMessage(_ event: XClientMessageEvent) {
        let id = UInt32(truncatingIfNeeded: event.data.l.0)
        switch event.message_type {
        case known.motifWmRemoveCommand:
            clientCommandRegistry.remove(id)
        case known.motifWmEnableCommand:
            clientCommandRegistry.setEnabled(
                true,
                id: id,
                for: UInt32(truncatingIfNeeded: event.data.l.1)
            )
        case known.motifWmDisableCommand:
            clientCommandRegistry.setEnabled(
                false,
                id: id,
                for: UInt32(truncatingIfNeeded: event.data.l.1)
            )
        case known.motifWmIncludeCommand:
            clientCommandRegistry.include(id, client: UInt32(truncatingIfNeeded: event.data.l.1))
        case known.motifWmInvokeCommand:
            invokeClientCommand(
                id,
                target: UInt64(truncatingIfNeeded: event.data.l.1),
                timestamp: lastUserTime
            )
        case known.motifWmRenameCommand:
            if let label = readStringProperty(event.message_type, from: event.window) {
                clientCommandRegistry.rename(id, to: label)
            }
        case known.motifWmRequestCommand:
            publishClientCommandRegistry(to: Window(truncatingIfNeeded: event.data.l.1))
        case known.motifWmDefineCommand:
            processClientCommandProperty(event.message_type, source: event.window)
        default:
            report("unknown client command message \(event.message_type)")
        }
    }

    func processClientCommandProperty(_ atom: Atom, source: Window = 0) {
        let owner = source == 0 ? root : source
        guard let definition = readStringProperty(atom, from: owner),
              let parsed = parseClientCommandDefinition(definition, source: owner) else {
            report("invalid client command definition property \(atom)")
            return
        }
        clientCommandRegistry.define(
            id: parsed.id,
            selectionOwner: parsed.selectionOwner,
            parent: parsed.parent,
            name: parsed.name,
            label: parsed.label,
            notifyWindow: parsed.notifyWindow
        )
    }

    func parseClientCommandDefinition(
        _ definition: String,
        source: Window
    ) -> (
        id: UInt32,
        selectionOwner: UInt32,
        parent: UInt32,
        name: String,
        label: String,
        notifyWindow: UInt32
    )? {
        let fields = definition.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 5,
              let id = UInt32(fields[0]),
              let selectionOwner = UInt32(fields[1]),
              let parent = UInt32(fields[2]) else { return nil }
        let notifyWindow = fields.count >= 6 ? UInt32(fields[5]) ?? UInt32(source) : UInt32(source)
        return (id, selectionOwner, parent, fields[3], fields[4], notifyWindow)
    }

    func invokeClientCommand(_ id: UInt32, target: UInt64, timestamp: Time) {
        guard let command = clientCommandRegistry.command(id),
              command.isEnabled(for: UInt32(truncatingIfNeeded: target)) else {
            report("cannot invoke disabled or unknown client command \(id)")
            return
        }
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = Window(command.notifyWindow)
        event.xclient.message_type = known.motifWmInvokeCommand
        event.xclient.format = 32
        event.xclient.data.l = (
            Int(command.id),
            Int(target),
            Int(truncatingIfNeeded: timestamp),
            0,
            0
        )
        XSendEvent(display, Window(command.notifyWindow), 0, 0, &event)
    }

    func publishClientCommandRegistry(to requester: Window) {
        guard requester != 0 else { return }
        let entries = clientCommandRegistry.commands.values.sorted { $0.id < $1.id }.map {
            "\($0.id)|\($0.selectionOwner)|\($0.parent)|\($0.name)|\($0.label)|\($0.enabled ? 1 : 0)"
        }
        let bytes = Array(entries.joined(separator: "\n").utf8)
        bytes.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                requester,
                known.motifWmRequestCommand,
                known.utf8String,
                8,
                0,
                buffer.baseAddress,
                Int32(buffer.count)
            )
        }
    }
}
