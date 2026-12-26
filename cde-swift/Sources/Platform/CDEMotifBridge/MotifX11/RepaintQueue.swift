/// Something with damage that can wait for the end of an event batch.
public protocol Repaintable: AnyObject {
    func repaintNow()
}

/// The windows to repaint when the events at hand are handled.
///
/// X11EventLoop empties it once per batch, before it flushes the connection.
/// While no loop runs (start-up, programs with a loop of their own) adding a
/// window repaints it at once, so nothing can be left unpainted. X thread only.
public enum RepaintQueue {
    nonisolated(unsafe) private static var waiting: ContiguousArray<Repaintable> = []
    nonisolated(unsafe) private static var loops = 0

    public static func add(_ window: Repaintable) {
        if loops > 0 { waiting.append(window) } else { window.repaintNow() }
    }

    static func begin() { loops += 1 }

    static func end() {
        flush()
        loops -= 1
    }

    /// Painting may ask for another repaint; that one is done too, but not
    /// without end.
    public static func flush() {
        var rounds = 0
        while !waiting.isEmpty, rounds < 4 {
            let windows = waiting
            waiting.removeAll(keepingCapacity: true)
            for window in windows { window.repaintNow() }
            rounds += 1
        }
    }

    static var isEmpty: Bool { waiting.isEmpty }
}
