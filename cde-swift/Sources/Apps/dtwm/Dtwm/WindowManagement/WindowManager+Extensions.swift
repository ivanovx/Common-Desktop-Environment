import CX11
import CXext
import DtwmCore
import Foundation
import MotifX11

// X protocol extensions used by the window manager:
//
// SHAPE  – frames have rounded top corners; non-rectangular clients (xeyes,
//          oclock, splash screens) get a frame whose bounding region follows
//          the client plus title bar.
// SYNC   – _NET_WM_SYNC_REQUEST back-pressure for interactive resize: the
//          WM sends the next size only after the client has painted the
//          previous one. Fast clients resize at full rate, slow ones get
//          fewer, larger steps instead of an ever-growing backlog of
//          ConfigureNotify events (the classic "rubbery resize" lag).
extension WindowManager {
    private enum Shape {
        static let bounding: Int32 = 0
        static let set: Int32 = 0
        static let union: Int32 = 1
        static let notify: Int32 = 0
        static let notifyMask: UInt = 1
    }

    private enum SyncAttribute {
        static let counter: UInt = 1 << 0
        static let valueType: UInt = 1 << 1
        static let value: UInt = 1 << 2
        static let testType: UInt = 1 << 3
        static let events: UInt = 1 << 5
    }

    /// How long a resize waits for a client that does not answer the sync
    /// request before the WM continues without it.
    private static let syncTimeout: TimeInterval = 0.12

    func initializeExtensions() {
        var eventBase: Int32 = 0
        var errorBase: Int32 = 0
        if XShapeQueryExtension(display, &eventBase, &errorBase) != 0 {
            shapeEventBase = eventBase
        }
        var major: Int32 = 3
        var minor: Int32 = 0
        if XSyncQueryExtension(display, &eventBase, &errorBase) != 0,
           XSyncInitialize(display, &major, &minor) != 0 {
            syncEventBase = eventBase
        }
    }

    /// Extension events; returns true when handled.
    func processExtensionEvent(_ event: inout XEvent) -> Bool {
        if processKeyboardEvent(&event) { return true }
        if shapeEventBase >= 0, event.type == shapeEventBase + Shape.notify {
            let shapeEvent = withUnsafePointer(to: &event) {
                $0.withMemoryRebound(to: XShapeEvent.self, capacity: 1) { $0.pointee }
            }
            if shapeEvent.kind == Shape.bounding, let managed = windows[shapeEvent.window] {
                managed.shaped = shapeEvent.shaped != 0
                applyShape(managed)
            }
            return true
        }
        if syncEventBase >= 0, event.type == syncEventBase + 1 /* XSyncAlarmNotify */ {
            let alarmEvent = withUnsafePointer(to: &event) {
                $0.withMemoryRebound(to: XSyncAlarmNotifyEvent.self, capacity: 1) { $0.pointee }
            }
            if let client = syncAlarms[UInt(alarmEvent.alarm)], let managed = windows[client] {
                syncCompleted(managed)
            }
            return true
        }
        return false
    }

    // MARK: SHAPE

    /// Called once per managed client.
    func setupShape(_ managed: ManagedWindow) {
        guard shapeEventBase >= 0 else { return }
        XShapeSelectInput(display, managed.client, Shape.notifyMask)
        var boundingShaped: Int32 = 0
        var clipShaped: Int32 = 0
        var x: Int32 = 0, y: Int32 = 0, cx: Int32 = 0, cy: Int32 = 0
        var width: UInt32 = 0, height: UInt32 = 0, cw: UInt32 = 0, ch: UInt32 = 0
        guard XShapeQueryExtents(display, managed.client, &boundingShaped, &x, &y, &width, &height,
                                 &clipShaped, &cx, &cy, &cw, &ch) != 0 else { return }
        managed.shaped = boundingShaped != 0
        if managed.shaped { applyShape(managed) }
    }

    /// Re-shapes the frame when its size or corner style changed; moves
    /// cost no request.
    func updateFrameShape(_ managed: ManagedWindow) {
        let layout = managed.layout
        let wanted = FrameShape(width: layout.frameWidth, height: layout.frameHeight, rounded: managed.roundedCorners)
        guard managed.appliedFrameShape != wanted else { return }
        applyShape(managed)
    }

    /// Frame bounding region: the frame with rounded top corners. For a
    /// shaped client only the title bar, joined with the client's own shape.
    func applyShape(_ managed: ManagedWindow) {
        guard shapeEventBase >= 0 else { return }
        let layout = managed.layout
        let rounded = managed.roundedCorners
        let previous = managed.appliedFrameShape
        managed.appliedFrameShape = FrameShape(width: layout.frameWidth, height: layout.frameHeight, rounded: rounded)
        if managed.shaped {
            XShapeCombineShape(display, managed.frame, Shape.bounding, Int32(layout.clientX), Int32(layout.clientY),
                               managed.client, Shape.bounding, Shape.set)
            guard layout.clientY > 0 else { return }
            combineFrame(managed, width: layout.frameWidth, height: layout.clientY, rounded: rounded,
                         operation: Shape.union)
        } else if rounded {
            combineFrame(managed, width: layout.frameWidth, height: layout.frameHeight, rounded: true,
                         operation: Shape.set)
        } else if previous != nil {
            // Back to a plain rectangle; a new frame already is one.
            XShapeCombineMask(display, managed.frame, Shape.bounding, 0, 0, 0, Shape.set)
        }
    }

    private func combineFrame(_ managed: ManagedWindow, width: Int, height: Int, rounded: Bool, operation: Int32) {
        let insets = rounded ? FrameCorner.insets.filter { $0 * 2 < width }.prefix(height) : []
        var rectangles = insets.enumerated().map { row, inset in
            XRectangle(x: Int16(inset), y: Int16(row), width: UInt16(clamping: width - inset * 2), height: 1)
        }
        if height > insets.count {
            rectangles.append(XRectangle(x: 0, y: Int16(insets.count), width: UInt16(clamping: width),
                                         height: UInt16(clamping: height - insets.count)))
        }
        XShapeCombineRectangles(display, managed.frame, Shape.bounding, 0, 0, &rectangles, Int32(rectangles.count),
                                operation, 3 /* YXBanded */)
    }

    // MARK: SYNC

    /// Reads _NET_WM_SYNC_REQUEST_COUNTER and arms an alarm on it.
    func setupSync(_ managed: ManagedWindow) {
        guard syncEventBase >= 0,
              supportsProtocol(atoms["_NET_WM_SYNC_REQUEST"], client: managed.client),
              let counter = props.readLongs(from: managed.client, property: atoms["_NET_WM_SYNC_REQUEST_COUNTER"],
                                            type: XPredefinedAtom.cardinal, limit: 1).first,
              counter != 0 else { return }
        managed.syncCounter = UInt(counter)
        managed.syncValue = 0
        var attributes = XSyncAlarmAttributes()
        attributes.trigger.counter = XSyncCounter(counter)
        attributes.trigger.value_type = XSyncAbsolute
        attributes.trigger.wait_value = Self.syncValue(0)
        attributes.trigger.test_type = XSyncPositiveComparison
        attributes.events = 1
        let alarm = XSyncCreateAlarm(
            display,
            SyncAttribute.counter | SyncAttribute.valueType | SyncAttribute.value
                | SyncAttribute.testType | SyncAttribute.events,
            &attributes
        )
        guard alarm != 0 else { managed.syncCounter = 0; return }
        managed.syncAlarm = UInt(alarm)
        syncAlarms[UInt(alarm)] = managed.client
    }

    func teardownSync(_ managed: ManagedWindow) {
        guard managed.syncAlarm != 0 else { return }
        syncAlarms.removeValue(forKey: managed.syncAlarm)
        XSyncDestroyAlarm(display, XSyncAlarm(managed.syncAlarm))
        managed.syncAlarm = 0
        managed.syncCounter = 0
        managed.awaitingSync = false
    }

    /// Before a resize step: announce the counter value the client must
    /// reach once it has painted the new size. Returns false when the
    /// previous step is still being painted (the caller keeps the step
    /// pending; syncCompleted or the timeout flushes it).
    func beginSyncedResize(_ managed: ManagedWindow) -> Bool {
        guard managed.syncAlarm != 0 else { return true }
        if managed.awaitingSync { return false }
        managed.syncValue += 1
        let value = managed.syncValue
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.window = managed.client
        event.xclient.message_type = wmProtocols
        event.xclient.format = 32
        event.xclient.data.l = (
            Int(atoms["_NET_WM_SYNC_REQUEST"]), Int(truncatingIfNeeded: lastUserTime),
            Int(UInt32(truncatingIfNeeded: value)), Int(Int32(truncatingIfNeeded: value >> 32)), 0
        )
        XSendEvent(display, managed.client, 0, 0, &event)
        var attributes = XSyncAlarmAttributes()
        attributes.trigger.wait_value = Self.syncValue(value)
        XSyncChangeAlarm(display, XSyncAlarm(managed.syncAlarm), SyncAttribute.value, &attributes)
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

    private static func syncValue(_ value: Int64) -> XSyncValue {
        XSyncValue(hi: Int32(truncatingIfNeeded: value >> 32), lo: UInt32(truncatingIfNeeded: value))
    }
}
