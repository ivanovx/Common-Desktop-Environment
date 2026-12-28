import CX11
import DtwmCore
import Foundation
import MotifX11

// The X protocol extensions in the life of a window: the shape of its frame,
// and _NET_WM_SYNC_REQUEST back-pressure for interactive resize. The WM sends
// the next size only after the client has painted the previous one: fast
// clients resize at full rate, slow ones get fewer, larger steps instead of an
// ever-growing backlog of ConfigureNotify events (the classic "rubbery resize").
extension WindowManager {
    /// How long a resize waits for a client that does not answer the sync
    /// request before the WM continues without it.
    private static let syncTimeout: TimeInterval = 0.12

    /// Extension events; returns true when handled.
    func processExtensionEvent(_ event: inout XEvent) -> Bool {
        if processKeyboardEvent(&event) { return true }
        if let shapes, shapes.isNotice(event) {
            if let (window, isShaped) = shapes.change(in: &event), let managed = windows[window] {
                managed.shaped = isShaped
                shapes.apply(to: managed)
            }
            return true
        }
        if let resizeSync, resizeSync.isNotice(event) {
            if let client = resizeSync.client(of: &event), let managed = windows[client] { syncCompleted(managed) }
            return true
        }
        return false
    }

    // MARK: SHAPE

    /// Called once per managed client.
    func setupShape(_ managed: ManagedWindow) {
        guard let shapes else { return }
        managed.shaped = shapes.follow(managed.client)
        if managed.shaped { shapes.apply(to: managed) }
    }

    /// Re-shapes the frame when its size or corner style changed; moves
    /// cost no request.
    func updateFrameShape(_ managed: ManagedWindow) {
        let layout = managed.layout
        let wanted = FrameShape(width: layout.frameWidth, height: layout.frameHeight, rounded: managed.roundedCorners)
        guard managed.appliedFrameShape != wanted else { return }
        shapes?.apply(to: managed)
    }

    // MARK: SYNC

    /// Reads _NET_WM_SYNC_REQUEST_COUNTER and arms an alarm on it.
    func setupSync(_ managed: ManagedWindow) {
        guard let resizeSync,
              supportsProtocol(atoms["_NET_WM_SYNC_REQUEST"], client: managed.client),
              let counter = props.readLongs(from: managed.client, property: atoms["_NET_WM_SYNC_REQUEST_COUNTER"],
                                            type: XPredefinedAtom.cardinal, limit: 1).first,
              counter != 0 else { return }
        managed.syncValue = 0
        managed.syncAlarm = resizeSync.makeAlarm(on: counter, of: managed.client) ?? 0
    }

    func teardownSync(_ managed: ManagedWindow) {
        guard managed.syncAlarm != 0 else { return }
        resizeSync?.destroy(managed.syncAlarm)
        managed.syncAlarm = 0
        managed.awaitingSync = false
    }

    /// Before a resize step: announce the counter value the client must
    /// reach once it has painted the new size. Returns false when the
    /// previous step is still being painted (the caller keeps the step
    /// pending; syncCompleted or the timeout flushes it).
    func beginSyncedResize(_ managed: ManagedWindow) -> Bool {
        guard let resizeSync, managed.syncAlarm != 0 else { return true }
        if managed.awaitingSync { return false }
        managed.syncValue += 1
        let value = managed.syncValue
        props.sendClientMessage(to: managed.client, window: managed.client, type: known.wmProtocols, data: (
            Int(atoms["_NET_WM_SYNC_REQUEST"]), Int(truncatingIfNeeded: lastUserTime),
            Int(UInt32(truncatingIfNeeded: value)), Int(Int32(truncatingIfNeeded: value >> 32)), 0
        ))
        resizeSync.wait(for: value, managed.syncAlarm)
        managed.awaitingSync = true
        let client = managed.client
        scheduler.schedule("sync-timeout-\(client)", after: Self.syncTimeout) { [unowned self] in
            if let managed = windows[client], managed.awaitingSync { syncCompleted(managed) }
        }
        return true
    }

    /// The client painted the last requested size (or timed out).
    func syncCompleted(_ managed: ManagedWindow) {
        guard managed.awaitingSync else { return }
        managed.awaitingSync = false
        scheduler.cancel("sync-timeout-\(managed.client)")
        if pendingResize?.client == managed.client { flushPendingResize() }
    }
}
