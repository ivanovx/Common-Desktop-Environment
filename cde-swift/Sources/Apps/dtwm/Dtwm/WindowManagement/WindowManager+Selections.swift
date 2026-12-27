import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// WM selections and the CDE WSM selection protocol.
extension WindowManager {
    func handleSelectionRequest(_ incoming: XSelectionRequestEvent) {
        var request = incoming
        if request.property == 0 { request.property = request.target }
        guard selectionOwners.contains(request.selection) else { return }
        if wsmTransport.handle(
            request,
            formats: WSMProtocol.ConfigFormats(),
            additionalTargets: [
                known.motifWmDefineCommand, known.motifWmIncludeCommand,
                known.motifWmRemoveCommand, known.motifWmEnableCommand,
                known.motifWmDisableCommand, known.motifWmRenameCommand,
                known.motifWmInvokeCommand, known.motifWmRequestCommand,
            ],
            dispatch: { [weak self] in
                guard let self else { return nil }
                return self.onWsmRequest?($0) ?? self.handleWsmRequest($0)
            },
            convertAdditional: { [weak self] in self?.processSelectionCommand($0) ?? false }
        ) {
            return
        }
        var property = request.property
        let converted: Bool
        switch request.target {
        case known.targets:
            converted = writeSelectionAtoms(clientCommandSelectionTargets,
                                            request: request, propertyType: Atom(4))
        case known.timestampAtom:
            converted = writeSelectionLongs([Int(request.time)], request: request)
        case known.multiple:
            converted = convertMultipleSelection(request)
        case known.motifWmDefineCommand, known.motifWmIncludeCommand, known.motifWmRemoveCommand,
             known.motifWmEnableCommand, known.motifWmDisableCommand, known.motifWmRenameCommand,
             known.motifWmRequestCommand:
            converted = processSelectionCommand(request)
        default:
            converted = false
        }
        if !converted { property = 0 }
        var notification = XEvent()
        notification.xselection.type = 31
        notification.xselection.display = display
        notification.xselection.requestor = request.requestor
        notification.xselection.selection = request.selection
        notification.xselection.target = request.target
        notification.xselection.property = property
        notification.xselection.time = request.time
        XSendEvent(display, request.requestor, 0, 0, &notification)
    }

    var wsmConfigFormats: WSMProtocol.ConfigFormats {
        let scalar = { (name: String) in WSMProtocol.Attribute(name: name, size: 32, isList: false) }
        return WSMProtocol.ConfigFormats(
            acceptsDiffs: true,
            global: [scalar("currentWorkspace"), scalar("workspaceCount")],
            window: [scalar("workspace")],
            icon: [scalar("workspace")]
        )
    }

    /// Implements the WM side of the WSM selection protocol.  Values are
    /// deliberately limited to state the Swift WM owns; unsupported/invalid
    /// operations fail conversion instead of returning fabricated data.
    func handleWsmRequest(_ request: WSMProtocol.Request) -> WSMProtocol.Reply? {
        switch request {
        case .connect(let versions):
            return versions.contains(1) ? .connect(version: 1) : nil
        case .extensions:
            return .extensions([])
        case .configFormat:
            return .configFormat(wsmConfigFormats)
        case .getState(let window, _):
            if window == 0 {
                return .getState([.init(window: 0, data: [
                    .init(name: "currentWorkspace", value: .scalar(UInt32(workspaces.current))),
                    .init(name: "workspaceCount", value: .scalar(UInt32(workspaces.count))),
                ])])
            }
            guard let (managed, _) = wsmManagedWindow(window) else {
                return .getState([])
            }
            return .getState([wsmWindowInfo(managed, encodedWindow: window)])
        case .setState(let windowsToUpdate):
            for info in windowsToUpdate {
                for item in info.data {
                    guard case .scalar(let rawValue) = item.value else { return nil }
                    switch item.name.lowercased() {
                    case "currentworkspace" where info.window == 0:
                        let index = Int(rawValue)
                        guard workspaces.contains(index) else { return nil }
                        selectWorkspace(index)
                    case "workspace":
                        guard let (managed, _) = wsmManagedWindow(info.window) else { return nil }
                        if rawValue == UInt32.max {
                            managed.workspace = nil
                            managed.occupiedWorkspaces = nil
                        } else {
                            let index = Int(rawValue)
                            guard workspaces.contains(index) else { return nil }
                            managed.workspace = index
                            managed.occupiedWorkspaces = [index]
                        }
                        managed.hasExplicitWorkspace = true
                        publishWindowWorkspace(managed)
                        updateVisibility(managed)
                        reconcileActiveWindow()
                    default:
                        return nil
                    }
                }
            }
            return .setState
        case .registerWindow(let window):
            guard let (managed, _) = wsmManagedWindow(window) else { return nil }
            return .registerWindow(wsmWindowInfo(managed).data)
        case .getBackgroundWindow(let requestedScreen):
            guard Int32(requestedScreen) == screen else { return nil }
            let candidate = wsmBackgroundWindow != 0
                ? wsmBackgroundWindow
                : (desktopWindows.sorted().first ?? root)
            return .getBackgroundWindow(UInt32(truncatingIfNeeded: candidate))
        case .setBackgroundWindow(let rawWindow):
            let window = Window(truncatingIfNeeded: rawWindow & WSMProtocol.windowMask)
            guard window == root || isDesktopWindow(window) else { return nil }
            if window != root { registerDesktopWindow(window) }
            wsmBackgroundWindow = window
            XMapWindow(display, window)
            XLowerWindow(display, window)
            return .setBackgroundWindow(UInt32(truncatingIfNeeded: window))
        case .windows(let locationFlags, let properties, let matches):
            publishClientStackingList()
            return .windows(wsmWindowEntries(
                locationFlags: locationFlags,
                properties: properties,
                matches: matches
            ))
        case .focus:
            return .focus(UInt32(truncatingIfNeeded: activeClient ?? 0))
        case .pointer:
            var rootWindow: Window = 0
            var child: Window = 0
            var rootX: Int32 = 0
            var rootY: Int32 = 0
            var childX: Int32 = 0
            var childY: Int32 = 0
            var mask: UInt32 = 0
            guard XQueryPointer(
                display, root, &rootWindow, &child, &rootX, &rootY,
                &childX, &childY, &mask
            ) != 0 else { return .pointer(window: 0, locationFlags: 0) }
            guard let (managed, location) = wsmManagedWindow(UInt32(truncatingIfNeeded: child)) else {
                return .pointer(window: UInt32(truncatingIfNeeded: child), locationFlags: 0)
            }
            return .pointer(window: UInt32(truncatingIfNeeded: managed.client), locationFlags: location)
        }
    }

    func wsmWindowInfo(
        _ managed: ManagedWindow,
        encodedWindow: UInt32? = nil
    ) -> WSMProtocol.WindowInfo {
        WSMProtocol.WindowInfo(
            window: encodedWindow ?? UInt32(truncatingIfNeeded: managed.client),
            data: [.init(
                name: "workspace",
                value: .scalar(UInt32(truncatingIfNeeded: managed.workspace ?? Int(UInt32.max)))
            )]
        )
    }

    /// Resolves an XID through client, frame and icon ancestry, matching the
    /// lookup performed by C `GetPCD` after stripping the WSM special-ID bits.
    func wsmManagedWindow(_ rawWindow: UInt32) -> (ManagedWindow, UInt32)? {
        let window = Window(truncatingIfNeeded: rawWindow & WSMProtocol.windowMask)
        if let managed = windows[window] { return (managed, 0) }
        if let client = clientForFrame[window], let managed = windows[client] { return (managed, 1) }
        if let client = clientForIcon[window], let managed = windows[client] { return (managed, 2) }

        var current = window
        var visited: Set<Window> = []
        while current != 0, visited.insert(current).inserted {
            var treeRoot: Window = 0
            var parent: Window = 0
            var children: UnsafeMutablePointer<Window>?
            var count: UInt32 = 0
            guard XQueryTree(display, current, &treeRoot, &parent, &children, &count) != 0 else { break }
            if let children { XFree(children) }
            if let managed = windows[parent] { return (managed, 0) }
            if let client = clientForFrame[parent], let managed = windows[client] { return (managed, 1) }
            if let client = clientForIcon[parent], let managed = windows[client] { return (managed, 2) }
            if parent == treeRoot || parent == current { break }
            current = parent
        }
        return nil
    }

    func wsmWindowEntries(
        locationFlags: UInt32,
        properties: [UInt32],
        matches: [WSMProtocol.AttributePair]
    ) -> [WSMProtocol.WindowEntry] {
        let requestedLocations: [(UInt32, (ManagedWindow) -> (Window, Bool))] = [
            (0, { ($0.client, false) }),
            (1, { ($0.frame, false) }),
            (2, { ($0.icon?.window ?? 0, true) }),
        ].filter { locationFlags & (1 << $0.0) != 0 }
        return windowOrder.compactMap { client in
            guard let managed = windows[client] else { return nil }
            let locatedWindows = requestedLocations.map { $0.1(managed) }.filter { $0.0 != 0 }
            guard !locatedWindows.isEmpty else { return nil }
            var matchingProperties: [UInt32] = []
            for (index, property) in properties.enumerated() {
                let pair = matches.indices.contains(index) ? matches[index] : .init(allowed: [], prohibited: [])
                let matched = locatedWindows.contains { entry in
                    guard let values = wsmPropertyValues(window: entry.0, property: Atom(property)) else {
                        return false
                    }
                    return pair.allowed.allSatisfy(values.contains)
                        && pair.prohibited.allSatisfy { !values.contains($0) }
                }
                if matched { matchingProperties.append(property) }
            }
            if !properties.isEmpty && matchingProperties.isEmpty { return nil }
            return WSMProtocol.WindowEntry(windows: locatedWindows.map { entry in
                let id = UInt32(truncatingIfNeeded: entry.0) & WSMProtocol.windowMask
                return entry.1 ? id | WSMProtocol.iconWindowTag : id
            },
                                           matchProperties: matchingProperties)
        }
    }

    func wsmPropertyValues(window: Window, property: Atom) -> [UInt32]? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, 4096, 0, 0,
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, type != 0, format == 32, remaining == 0 else { return nil }
        guard count > 0 else { return [] }
        guard let data else { return nil }
        let values = UnsafeRawPointer(data).assumingMemoryBound(to: CLong.self)
        return (0..<Int(count)).map { UInt32(truncatingIfNeeded: values[$0]) }
    }

    func writeSelectionAtoms(_ atoms: [Atom], request: XSelectionRequestEvent,
                                     propertyType: Atom) -> Bool {
        let property = request.property == 0 ? request.target : request.property
        return atoms.withUnsafeBufferPointer { buffer in
            XChangeProperty(
                display, request.requestor, property, propertyType, 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            ) != 0
        }
    }

    func writeSelectionLongs(_ values: [Int], request: XSelectionRequestEvent) -> Bool {
        let property = request.property == 0 ? request.target : request.property
        return values.withUnsafeBufferPointer { buffer in
            XChangeProperty(
                display, request.requestor, property, Atom(19), 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            ) != 0
        }
    }

    func convertMultipleSelection(_ request: XSelectionRequestEvent) -> Bool {
        guard let atoms = readSelectionAtoms(request) else { return false }
        var output: [Atom] = []
        var cursor = 0
        while cursor + 1 < atoms.count {
            let target = atoms[cursor]
            var nested = request
            nested.target = target
            nested.property = atoms[cursor + 1]
            let converted: Bool
            if target == known.targets {
                converted = writeSelectionAtoms(clientCommandSelectionTargets,
                                                request: nested, propertyType: Atom(4))
            } else if target == known.timestampAtom {
                converted = writeSelectionLongs([Int(request.time)], request: nested)
            } else {
                converted = processSelectionCommand(nested)
            }
            output.append(target)
            output.append(converted ? nested.property : 0)
            cursor += 2
        }
        let property = request.property == 0 ? request.target : request.property
        var resultRequest = request
        resultRequest.property = property
        return writeSelectionAtoms(output, request: resultRequest, propertyType: known.atomPair)
    }

    var clientCommandSelectionTargets: [Atom] {
        [known.targets, known.multiple, known.timestampAtom]
            + wsmTransport.supportedTargets.filter {
                $0 != known.targets && $0 != known.multiple && $0 != known.timestampAtom
            }
            + [
                known.motifWmDefineCommand, known.motifWmIncludeCommand,
                known.motifWmRemoveCommand, known.motifWmEnableCommand,
                known.motifWmDisableCommand, known.motifWmRenameCommand,
                known.motifWmInvokeCommand, known.motifWmRequestCommand,
            ]
    }

    func processSelectionCommand(_ request: XSelectionRequestEvent) -> Bool {
        guard let bytes = readSelectionBytes(request) else { return false }
        var decoder = SelectionDecoder(bytes)
        switch request.target {
        case known.motifWmDefineCommand:
            guard let id = decoder.card32(), let selection = decoder.card32(),
                  let parent = decoder.card32(), let name = decoder.string(),
                  let label = decoder.string() else { return false }
            clientCommandRegistry.define(
                id: id,
                selectionOwner: selection,
                parent: parent,
                name: name,
                label: label,
                notifyWindow: UInt32(request.requestor)
            )
        case known.motifWmIncludeCommand:
            guard let _ = decoder.card8(), let id = decoder.card32(),
                  let _ = decoder.card32(), let count = decoder.card32() else { return false }
            for _ in 0..<Int(count) {
                guard let encoded = decoder.card32() else { return false }
                clientCommandRegistry.include(id, client: encoded & 0x3FFF_FFFF)
            }
        case known.motifWmRemoveCommand, known.motifWmEnableCommand, known.motifWmDisableCommand:
            guard let id = decoder.card32() else { return false }
            if request.target == known.motifWmRemoveCommand {
                clientCommandRegistry.remove(id)
            } else {
                clientCommandRegistry.setEnabled(
                    request.target == known.motifWmEnableCommand,
                    id: id,
                    for: nil
                )
            }
        case known.motifWmRenameCommand:
            guard let id = decoder.card32(), let label = decoder.string() else { return false }
            clientCommandRegistry.rename(id, to: label)
        case known.motifWmRequestCommand:
            let bytes = Array(clientCommandRegistry.commands.values.sorted { $0.id < $1.id }.map {
                "\($0.id)|\($0.selectionOwner)|\($0.parent)|\($0.name)|\($0.label)|\($0.enabled ? 1 : 0)"
            }.joined(separator: "\n").utf8)
            return bytes.withUnsafeBufferPointer { buffer in
                XChangeProperty(
                    display, request.requestor,
                    request.property == 0 ? request.target : request.property,
                    known.utf8String, 8, 0, buffer.baseAddress, Int32(buffer.count)
                ) != 0
            }
        default:
            return false
        }
        return true
    }

    func readSelectionBytes(_ request: XSelectionRequestEvent) -> [UInt8]? {
        guard request.property != 0 else { return nil }
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var pointer: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, request.requestor, request.property, 0, 1 << 16, 1, 0,
            &type, &format, &count, &remaining, &pointer
        )
        defer { if let pointer { XFree(pointer) } }
        guard status == 0, type == request.selection, remaining == 0,
              format == 8, let pointer else { return nil }
        return Array(UnsafeBufferPointer(start: pointer, count: Int(count)))
    }

    func readSelectionAtoms(_ request: XSelectionRequestEvent) -> [Atom]? {
        let property = request.property == 0 ? request.target : request.property
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var pointer: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, request.requestor, property, 0, 1 << 16, 1, known.atomPair,
            &type, &format, &count, &remaining, &pointer
        )
        defer { if let pointer { XFree(pointer) } }
        guard status == 0, type == known.atomPair, format == 32, remaining == 0,
              count.isMultiple(of: 2), let pointer else { return nil }
        let words = UnsafeRawPointer(pointer).assumingMemoryBound(to: CLong.self)
        return (0..<Int(count)).map { Atom(truncatingIfNeeded: words[$0]) }
    }

    struct SelectionDecoder {
        private let bytes: [UInt8]
        private var offset = 0
        init(_ bytes: [UInt8]) { self.bytes = bytes }

        mutating func card8() -> UInt8? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func card32() -> UInt32? {
            guard offset + 4 <= bytes.count else { return nil }
            let value = UInt32(bytes[offset]) << 24
                | UInt32(bytes[offset + 1]) << 16
                | UInt32(bytes[offset + 2]) << 8
                | UInt32(bytes[offset + 3])
            offset += 4
            return value
        }

        mutating func string() -> String? {
            guard offset < bytes.count, let length = card32(),
                  offset + Int(length) <= bytes.count else { return nil }
            let value = bytes[offset..<(offset + Int(length))]
            offset += Int(length)
            return String(decoding: value, as: UTF8.self)
        }
    }
}
