import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// ICCCM/EWMH property readers and writers.
extension WindowManager {
    func publishWindowState(_ managed: ManagedWindow) {
        var atoms: [Atom] = []
        if managed.restoreGeometry != nil {
            atoms.append(contentsOf: [known.netWmStateMaximizedVert, known.netWmStateMaximizedHorz])
        }
        if managed.minimized { atoms.append(known.netWmStateHidden) }
        if managed.alwaysOnTop { atoms.append(known.netWmStateAbove) }
        if managed.alwaysBelow { atoms.append(known.netWmStateBelow) }
        if managed.fullscreenGeometry != nil { atoms.append(known.netWmStateFullscreen) }
        if managed.demandsAttention { atoms.append(known.netWmStateDemandsAttention) }
        if managed.modal { atoms.append(known.netWmStateModal) }
        if managed.workspace == nil { atoms.append(self.atoms["_NET_WM_STATE_STICKY"]) }
        if managed.skipTaskbar { atoms.append(known.netWmStateSkipTaskbar) }
        if managed.skipPager { atoms.append(self.atoms["_NET_WM_STATE_SKIP_PAGER"]) }
        atoms.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                managed.client,
                known.netWmState,
                Atom(4),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
        invalidateStacking()
        invalidateFrontPanel()
    }

    func publishAllowedActions(_ managed: ManagedWindow) {
        var actions: [Atom] = []
        if managed.policy.canMove { actions.append(known.netWmActionMove) }
        if managed.policy.canResize { actions.append(known.netWmActionResize) }
        if managed.policy.canMinimize { actions.append(known.netWmActionMinimize) }
        if managed.policy.canMaximize {
            actions.append(contentsOf: [known.netWmActionMaximizeHorz, known.netWmActionMaximizeVert])
        }
        if managed.policy.canClose { actions.append(known.netWmActionClose) }
        actions.append(contentsOf: [
            atoms["_NET_WM_ACTION_FULLSCREEN"], atoms["_NET_WM_ACTION_CHANGE_DESKTOP"],
            atoms["_NET_WM_ACTION_ABOVE"], atoms["_NET_WM_ACTION_BELOW"], atoms["_NET_WM_ACTION_STICK"],
        ])
        actions.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                managed.client,
                known.netWmAllowedActions,
                Atom(4),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }

    func publishFrameExtents(_ managed: ManagedWindow) {
        let metrics = managed.policy.metrics
        let values = [metrics.border, metrics.border, metrics.border + metrics.titleHeight, metrics.border]
        values.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                managed.client,
                known.netFrameExtents,
                Atom(6),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }

    func sendProtocol(_ protocolAtom: Atom, to client: Window, timestamp: Time) {
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.window = client
        event.xclient.message_type = known.wmProtocols
        event.xclient.format = 32
        event.xclient.data.l = (Int(protocolAtom), Int(truncatingIfNeeded: timestamp), 0, 0, 0)
        XSendEvent(display, client, 0, 0, &event)
        XFlush(display)
    }

    func setWMState(_ client: Window, state: Int) {
        var values = [state, 0]
        values.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = XChangeProperty(
                display,
                client,
                known.wmState,
                known.wmState,
                32,
                0,
                UnsafeMutableRawPointer(base).assumingMemoryBound(to: UInt8.self),
                Int32(buffer.count)
            )
        }
    }

    func publishClientList() {
        let clients = clientListOrder.filter { windows[$0] != nil } + desktopWindows.sorted()
        writeWindowList(clients, property: known.netClientList)
        invalidateStacking()
        invalidateFrontPanel()
    }

    func writeWindowList(_ clients: [Window], property: Atom) {
        clients.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                root,
                property,
                Atom(33),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }

    func readLongs(from window: Window, property: Atom, type: Atom, limit: Int) -> [Int] {
        var actualType: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, limit, 0, type,
            &actualType, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, actualType != 0, (type == 0 || actualType == type),
              format == 32, let data else { return [] }
        return data.withMemoryRebound(to: UInt.self, capacity: Int(count)) { pointer in
            (0..<Int(count)).map { Int(pointer[$0] & UInt(UInt32.max)) }
        }
    }

    func writeCardinal(_ value: Int, to window: Window, property: Atom) {
        var stored = [value]
        stored.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = XChangeProperty(
                display,
                window,
                property,
                Atom(6),
                32,
                0,
                UnsafeMutableRawPointer(base).assumingMemoryBound(to: UInt8.self),
                1
            )
        }
    }

    func readCardinal(from window: Window, property: Atom) -> Int? {
        var actualType: Atom = 0
        var format: Int32 = 0
        var itemCount: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, 1, 0, Atom(6),
            &actualType, &format, &itemCount, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, actualType == Atom(6), format == 32, itemCount == 1, let data else { return nil }
        return data.withMemoryRebound(to: Int.self, capacity: 1) { Int($0[0]) }
    }

    func writeUtf8(_ value: String, to window: Window, property: Atom) {
        let bytes = Array(value.utf8)
        bytes.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display, window, property, known.utf8String, 8, 0,
                buffer.baseAddress, Int32(buffer.count)
            )
        }
    }

    func readStringProperty(_ property: Atom, from window: Window) -> String? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display,
            window,
            property,
            0,
            4096,
            0,
            0,
            &type,
            &format,
            &count,
            &remaining,
            &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, format == 8, count > 0, let data else { return nil }
        let value = String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        return value.split(separator: "\0", omittingEmptySubsequences: true).first.map(String.init)
    }

    func readCommand(from window: Window) -> [String] {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display,
            window,
            known.wmCommand,
            0,
            65536,
            0,
            0,
            &type,
            &format,
            &count,
            &remaining,
            &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, format == 8, count > 0, let data else { return [] }
        return UnsafeBufferPointer(start: data, count: Int(count))
            .split(separator: 0)
            .map { String(decoding: $0, as: UTF8.self) }
    }
}
