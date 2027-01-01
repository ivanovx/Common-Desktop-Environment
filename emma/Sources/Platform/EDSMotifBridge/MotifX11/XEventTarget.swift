import CX11

/// Something that owns one or more X windows and handles their events.
public protocol XEventTarget: AnyObject {
    /// Return true when the event was consumed.
    func handle(_ event: inout XEvent) -> Bool
}
