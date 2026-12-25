import CX11
import Foundation

// What the window-manager test programs (ewmhcheck, wmstress, wmclose, xshot)
// share: they talk to a running dtwm over a plain Xlib connection.

public func sleepMs(_ ms: Int) {
    var pause = timespec(tv_sec: ms / 1000, tv_nsec: (ms % 1000) * 1_000_000)
    nanosleep(&pause, nil)
}

public func nowMs() -> Double {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    return Double(ts.tv_sec) * 1000 + Double(ts.tv_nsec) / 1e6
}

/// Ignores X errors, counting them: the tools poke at windows that may vanish.
public var xErrors = 0
public func ignoreXErrors() {
    XSetErrorHandler { _, _ in
        xErrors += 1
        return 0
    }
}

/// Prints PASS/FAIL lines and counts the failures.
public final class Checks {
    public private(set) var failures = 0
    public init() {}
    public func check(_ ok: Bool, _ what: @autoclosure () -> String) {
        print("\(ok ? "PASS" : "FAIL") \(what())")
        fflush(stdout)
        if !ok { failures += 1 }
    }
    public func finish() -> Never {
        print("\(failures > 0 ? "FAILED" : "OK") (\(failures) failures)")
        exit(failures > 0 ? 1 : 0)
    }
}

// Display is an incomplete C struct: Swift sees the connection as an OpaquePointer.
public extension OpaquePointer {
    var root: Window { XDefaultRootWindow(self) }
    var screen: Int32 { XDefaultScreen(self) }
    var width: Int32 { XDisplayWidth(self, screen) }
    var height: Int32 { XDisplayHeight(self, screen) }

    func atom(_ name: String) -> Atom { XInternAtom(self, name, 0) }

    /// A 32-bit property as longs (Xlib hands them back as C longs).
    func longs(_ window: Window, _ property: Atom, _ type: Atom) -> [Int]? {
        var actual: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0, after: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        guard XGetWindowProperty(self, window, property, 0, 1024, 0, type, &actual, &format,
                                 &count, &after, &data) == Success, format == 32, let data else {
            if let data { XFree(data) }
            return nil
        }
        defer { XFree(data) }
        return data.withMemoryRebound(to: Int.self, capacity: Int(count)) { Array(UnsafeBufferPointer(start: $0, count: Int(count))) }
    }

    func setLongs(_ window: Window, _ property: Atom, _ type: Atom, _ values: [Int]) {
        var values = values
        let count = Int32(values.count)
        values.withUnsafeMutableBytes {
            _ = XChangeProperty(self, window, property, type, 32, PropModeReplace,
                                $0.baseAddress!.assumingMemoryBound(to: UInt8.self), count)
        }
    }

    func has(_ window: Window, _ property: Atom, _ value: Atom) -> Bool {
        longs(window, property, XA_ATOM)?.contains(Int(value)) ?? false
    }

    /// A ClientMessage to the root, as EWMH clients ask the window manager.
    func sendRootMessage(_ window: Window, _ type: Atom, _ l: [Int]) {
        var event = XEvent()
        event.xclient.type = ClientMessage
        event.xclient.window = window
        event.xclient.message_type = type
        event.xclient.format = 32
        withUnsafeMutableBytes(of: &event.xclient.data.l) { raw in
            let longs = raw.bindMemory(to: Int.self)
            for (i, v) in l.prefix(5).enumerated() { longs[i] = v }
        }
        XSendEvent(self, root, 0, SubstructureRedirectMask | SubstructureNotifyMask, &event)
        XFlush(self)
    }

    /// The parent of a window: its frame when the window manager reparented it.
    func parent(of window: Window) -> Window? {
        var rootReturn: Window = 0, parent: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        guard XQueryTree(self, window, &rootReturn, &parent, &children, &count) != 0 else { return nil }
        if let children { XFree(children) }
        return parent
    }

    func name(of window: Window) -> String? {
        var name: UnsafeMutablePointer<CChar>?
        guard XFetchName(self, window, &name) != 0, let name else { return nil }
        defer { XFree(name) }
        return String(cString: name)
    }
}

public func openDisplay(_ tool: String) -> OpaquePointer {
    guard let display = XOpenDisplay(nil) else {
        FileHandle.standardError.write(Data("\(tool): cannot open display\n".utf8))
        exit(2)
    }
    return display
}
