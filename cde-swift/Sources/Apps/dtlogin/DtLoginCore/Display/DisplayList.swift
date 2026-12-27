// Порт на dtlogin/dpylist.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public final class DisplayList {
    public private(set) var displays: [ManagedDisplay] = []
    public let logger: Logger

    /// В C: wakeupTime = -1 при махане на спрян (suspended) дисплей; wakeupTime е в dm.c.
    public var onSuspendedDisplayRemoved: () -> Void = {}

    public init(logger: Logger = .shared) {
        self.logger = logger
    }

    /// AnyDisplaysLeft
    public var anyDisplaysLeft: Bool { !displays.isEmpty }

    /// ForEachDisplay: безопасно е да се маха текущият дисплей в `body`.
    public func forEach(_ body: (ManagedDisplay) -> Void) {
        for d in displays { body(d) }
    }

    public func find(name: String) -> ManagedDisplay? { displays.first { $0.name == name } }
    public func find(pid: Int) -> ManagedDisplay? { displays.first { $0.pid == pid } }
    public func find(serverPid: Int) -> ManagedDisplay? { displays.first { $0.serverPid == serverPid } }
    public func find(sessionID: UInt32) -> ManagedDisplay? { displays.first { $0.sessionID == sessionID } }

    /// FindDisplayByAddress: само дисплеи, дошли по XDMCP.
    public func find(address: NetAddress, displayNumber: UInt16) -> ManagedDisplay? {
        displays.first {
            $0.displayType.origin == .fromXDMCP && $0.displayNumber == displayNumber
                && $0.from == address
        }
    }

    /// NewDisplay: най-новият е първи в списъка (както в C).
    @discardableResult
    public func new(name: String, displayClass: String?) -> ManagedDisplay? {
        guard let d = ManagedDisplay(name: name, displayClass: displayClass) else {
            logger.outOfMemory(logger.messages.message(set: 4, number: 16, default: "NewDisplay"))
            return nil
        }
        displays.insert(d, at: 0)
        return d
    }

    /// RemoveDisplay: маха от списъка и трие файла с автентикация, ако има такъв.
    public func remove(_ old: ManagedDisplay) {
        logger.debug("Removing display \(old.name) from display list.\n")
        guard let i = displays.firstIndex(where: { $0 === old }) else { return }
        displays.remove(at: i)

        if let authFile = old.resources.authFile { _ = unlink(authFile) }
        if old.status == .suspended { onSuspendedDisplayRemoved() }
    }
}
