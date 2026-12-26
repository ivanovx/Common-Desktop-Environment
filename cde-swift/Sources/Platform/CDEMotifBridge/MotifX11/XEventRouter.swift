import CX11

/// Something that owns one or more X windows and handles their events.
public protocol XEventTarget: AnyObject {
    /// Return true when the event was consumed.
    func handle(_ event: inout XEvent) -> Bool
}

/// Window → handler table.
///
/// Replaces linear "is it the menu? the dialog? the icon box?" chains with
/// one hash lookup per event. Targets are held weakly; a closed widget that
/// forgot to unregister simply stops receiving events.
public final class XEventRouter {
    private struct WeakTarget {
        weak var target: XEventTarget?
    }

    private var targets: [Window: WeakTarget] = [:]

    public init() {}

    public func register(_ window: Window, _ target: XEventTarget) {
        guard window != 0 else { return }
        targets[window] = WeakTarget(target: target)
    }

    public func unregister(_ window: Window) {
        targets.removeValue(forKey: window)
    }

    public func target(for window: Window) -> XEventTarget? {
        guard let entry = targets[window] else { return nil }
        if entry.target == nil { targets.removeValue(forKey: window) }
        return entry.target
    }

    /// Delivers `event`, in logical pixels, to the handler of its window, if
    /// any. An event that nobody took keeps its physical ones.
    public func route(_ event: inout XEvent) -> Bool {
        guard let target = target(for: event.xany.window) else { return false }
        guard DisplayScale.factor != 1 else { return target.handle(&event) }
        var logical = event
        DisplayScale.toLogical(&logical)
        return target.handle(&logical)
    }
}
