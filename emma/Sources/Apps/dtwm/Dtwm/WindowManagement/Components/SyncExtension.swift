import CX11
import CXext

/// SYNC: alarms on the counters with which clients tell that they have
/// painted a new size (_NET_WM_SYNC_REQUEST).
final class SyncExtension {
    private enum Attribute {
        static let counter: UInt = 1 << 0
        static let valueType: UInt = 1 << 1
        static let value: UInt = 1 << 2
        static let testType: UInt = 1 << 3
        static let events: UInt = 1 << 5
    }

    private let display: OpaquePointer
    private let firstEvent: Int32
    /// Alarm → client.
    private var clients: [UInt: Window] = [:]

    /// Nil when the server does not have it.
    init?(display: OpaquePointer) {
        var eventBase: Int32 = 0, errorBase: Int32 = 0
        var major: Int32 = 3, minor: Int32 = 0
        guard XSyncQueryExtension(display, &eventBase, &errorBase) != 0,
              XSyncInitialize(display, &major, &minor) != 0 else { return nil }
        self.display = display
        firstEvent = eventBase
    }

    /// An alarm on `counter`, or nil when the server refuses.
    func makeAlarm(on counter: Int, of client: Window) -> UInt? {
        var attributes = XSyncAlarmAttributes()
        attributes.trigger.counter = XSyncCounter(counter)
        attributes.trigger.value_type = XSyncAbsolute
        attributes.trigger.wait_value = Self.value(0)
        attributes.trigger.test_type = XSyncPositiveComparison
        attributes.events = 1
        let alarm = UInt(XSyncCreateAlarm(
            display,
            Attribute.counter | Attribute.valueType | Attribute.value | Attribute.testType | Attribute.events,
            &attributes
        ))
        guard alarm != 0 else { return nil }
        clients[alarm] = client
        return alarm
    }

    func destroy(_ alarm: UInt) {
        clients.removeValue(forKey: alarm)
        XSyncDestroyAlarm(display, XSyncAlarm(alarm))
    }

    /// The alarm goes off when the counter reaches `value`.
    func wait(for value: Int64, _ alarm: UInt) {
        var attributes = XSyncAlarmAttributes()
        attributes.trigger.wait_value = Self.value(value)
        XSyncChangeAlarm(display, XSyncAlarm(alarm), Attribute.value, &attributes)
    }

    func isNotice(_ event: XEvent) -> Bool { event.type == firstEvent + 1 /* XSyncAlarmNotify */ }

    /// Whose alarm went off.
    func client(of event: inout XEvent) -> Window? {
        let notice = withUnsafePointer(to: &event) {
            $0.withMemoryRebound(to: XSyncAlarmNotifyEvent.self, capacity: 1) { $0.pointee }
        }
        return clients[UInt(notice.alarm)]
    }

    private static func value(_ value: Int64) -> XSyncValue {
        XSyncValue(hi: Int32(truncatingIfNeeded: value >> 32), lo: UInt32(truncatingIfNeeded: value))
    }
}
