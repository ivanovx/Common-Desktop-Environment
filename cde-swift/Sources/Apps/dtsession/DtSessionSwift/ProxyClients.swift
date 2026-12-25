// Clients that do not speak XSMP (C SmWindow.c GetTopLevelWindows,
// SaveYourself, WaitForCommand; SmSave.c NotifyProxyClients,
// PrintStartupInfo; SmProperty.c GetStandardProperties). Before the XSMP
// clients save, every top level window that takes WM_SAVE_YOURSELF is asked
// to update WM_COMMAND; the commands are what the session restarts.

import DtsessionX11
import Foundation

enum ProxyClients {
    struct Scan {
        /// The windows of pre-XSMP clients, per screen, in stacking order.
        var windows: [(screen: Int, window: Window)] = []
        /// XSMP clients found among the windows: their screen.
        var xsmpScreens: [String: Int] = [:]
    }

    /// `NotifyProxyClients`. Uses a connection of its own, as it waits for
    /// PropertyNotify on other clients' windows. `timeout` is
    /// saveYourselfTimeout in seconds.
    static func notify(displayName: String, timeout: Int) -> Scan {
        var scan = Scan()
        guard let display = XOpenDisplay(displayName) else { return scan }
        defer { XCloseDisplay(display) }
        let clientIDAtom = XInternAtom(display, "SM_CLIENT_ID", 0)
        let leaderAtom = XInternAtom(display, "WM_CLIENT_LEADER", 0)
        let protocolsAtom = XInternAtom(display, "WM_PROTOCOLS", 0)
        let saveYourselfAtom = XInternAtom(display, "WM_SAVE_YOURSELF", 0)

        for screen in 0..<Int(XScreenCount(display)) {
            for window in topLevelWindows(display, screen: screen) {
                if WindowProperty.string(display, window, Atom(XA_WM_CLASS))?
                    .split(separator: "\0").first == "dtsession" { continue }
                // An XSMP client is saved through XSMP; its screen is kept.
                // C looks only at the window; the client leader is asked too.
                if let id = clientID(display, window, clientIDAtom, leaderAtom) {
                    scan.xsmpScreens[id] = screen
                    continue
                }
                saveYourself(display, window, protocolsAtom, saveYourselfAtom, timeout: timeout)
                scan.windows.append((screen, window))
            }
        }
        return scan
    }

    /// `PrintStartupInfo` for each window: WM_COMMAND, and the host when it
    /// is not this one.
    static func records(displayName: String, scan: Scan) -> [SessionDatabase.ProxyRecord] {
        guard !scan.windows.isEmpty, let display = XOpenDisplay(displayName) else { return [] }
        defer { XCloseDisplay(display) }
        return scan.windows.compactMap { screen, window in
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0 else { return nil }
            var argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
            var argc: Int32 = 0
            guard XGetCommand(display, window, &argv, &argc) != 0, let argv, argc > 0 else { return nil }
            let command = (0..<Int(argc)).compactMap { argv[$0].map { String(cString: $0) } }
            XFreeStringList(argv)
            guard let first = command.first, !first.isEmpty else { return nil }
            var host: String?
            var text = XTextProperty()
            if XGetWMClientMachine(display, window, &text) != 0, let value = text.value {
                let machine = String(cString: UnsafeRawPointer(value).assumingMemoryBound(to: CChar.self))
                XFree(value)
                if !isLocalHost(machine) { host = machine }
            }
            return SessionDatabase.ProxyRecord(clientHost: host, command: command, screenNumber: screen)
        }
    }

    // MARK: - windows

    /// `GetTopLevelWindows`: the children of the root, each replaced by
    /// the window with WM_STATE under it, then the windows dtwm embeds in
    /// the front panel (_DT_WORKSPACE_EMBEDDED_CLIENTS).
    static func topLevelWindows(_ display: OpaquePointer, screen: Int) -> [Window] {
        let root = XRootWindow(display, Int32(screen))
        let wmState = XInternAtom(display, "WM_STATE", 1)
        var result: [Window] = []
        for child in children(display, root) {
            result.append(clientWindow(display, child, wmState) ?? child)
        }
        let embedded = XInternAtom(display, "_DT_WORKSPACE_EMBEDDED_CLIENTS", 0)
        result += (WindowProperty.cardinals(display, root, embedded) ?? []).map { Window($0) }
        return result
    }

    private static func children(_ display: OpaquePointer, _ window: Window) -> [Window] {
        var rootReturn: Window = 0, parent: Window = 0
        var list: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        guard XQueryTree(display, window, &rootReturn, &parent, &list, &count) != 0, let list else { return [] }
        defer { XFree(list) }
        return Array(UnsafeBufferPointer(start: list, count: Int(count)))
    }

    /// `GetTopLevelWindowInfo`: the first window with WM_STATE, depth first.
    private static func clientWindow(_ display: OpaquePointer, _ window: Window, _ wmState: Atom) -> Window? {
        guard wmState != 0 else { return nil }
        var attributes = XWindowAttributes()
        guard XGetWindowAttributes(display, window, &attributes) != 0 else { return nil }
        var type = Atom(0), format: Int32 = 0, items: UInt = 0, after: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        _ = XGetWindowProperty(display, window, wmState, 0, 2, 0, wmState, &type, &format, &items, &after, &data)
        if let data { XFree(data) }
        if type == wmState { return window }
        for child in children(display, window) {
            if let found = clientWindow(display, child, wmState) { return found }
        }
        return nil
    }

    private static func clientID(_ display: OpaquePointer, _ window: Window, _ idAtom: Atom, _ leaderAtom: Atom) -> String? {
        if let id = WindowProperty.string(display, window, idAtom), !id.isEmpty { return id }
        if let leader = WindowProperty.cardinals(display, window, leaderAtom, type: Atom(XA_WINDOW), count: 1)?.first,
           leader != 0, let id = WindowProperty.string(display, Window(leader), idAtom), !id.isEmpty {
            return id
        }
        return nil
    }

    /// `SaveYourself` and `WaitForCommand`: WM_SAVE_YOURSELF to a window
    /// that takes it, then up to `timeout` seconds for WM_COMMAND to change.
    private static func saveYourself(_ display: OpaquePointer, _ window: Window, _ protocolsAtom: Atom,
                                     _ saveYourselfAtom: Atom, timeout: Int) {
        var protocols: UnsafeMutablePointer<Atom>?
        var count: Int32 = 0
        guard XGetWMProtocols(display, window, &protocols, &count) != 0, let protocols else { return }
        let takesIt = UnsafeBufferPointer(start: protocols, count: Int(count)).contains(saveYourselfAtom)
        XFree(protocols)
        guard takesIt else { return }

        XSelectInput(display, window, Int(PropertyChangeMask))
        var event = XEvent()
        event.xclient.type = ClientMessage
        event.xclient.window = window
        event.xclient.message_type = protocolsAtom
        event.xclient.format = 32
        withUnsafeMutableBytes(of: &event.xclient.data) { buffer in
            let longs = buffer.bindMemory(to: Int.self)
            longs[0] = Int(bitPattern: UInt(saveYourselfAtom))
            longs[1] = Int(CurrentTime)
        }
        guard XSendEvent(display, window, 0, 0, &event) != 0 else {
            fputs("dtsession-swift: client message failed; client information will not be saved\n", stderr)
            return
        }
        XFlush(display)

        let deadline = Date().addingTimeInterval(TimeInterval(max(1, timeout)))
        let fd = XConnectionNumber(display)
        var updated = false
        while !updated && Date() < deadline {
            while XPending(display) > 0 {
                var next = XEvent()
                XNextEvent(display, &next)
                if next.type == PropertyNotify && next.xproperty.window == window
                    && next.xproperty.atom == Atom(XA_WM_COMMAND) {
                    updated = true
                }
            }
            if updated { break }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            _ = poll(&descriptor, 1, Int32(max(1, min(250, deadline.timeIntervalSinceNow * 1000))))
        }
        if !updated {
            var name: UnsafeMutablePointer<CChar>?
            if XFetchName(display, window, &name) != 0, let name {
                fputs("dtsession-swift: session information not updated for client \(String(cString: name))\n", stderr)
                XFree(name)
            }
        }
        XSelectInput(display, window, 0)
    }

    /// `DtIsLocalHostP`.
    static func isLocalHost(_ host: String) -> Bool {
        let name = host.lowercased()
        if name.isEmpty || name == "localhost" || name.hasPrefix("127.") || name == "::1" { return true }
        let local = ProcessInfo.processInfo.hostName.lowercased()
        let short = local.split(separator: ".").first.map(String.init) ?? local
        return name == local || name == short || name.split(separator: ".").first.map(String.init) == short
    }
}
