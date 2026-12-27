// Порт на dtlogin/protodpy.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public final class ProtoDisplayList {
    public private(set) var protoDisplays: [ProtoDisplay] = []

    public init() {}

    @usableFromInline static func currentTime() -> Int { Int(time(nil)) }

    /// FindProtoDisplay
    public func find(address: NetAddress, displayNumber: UInt16) -> ProtoDisplay? {
        protoDisplays.first { $0.displayNumber == displayNumber && $0.address == address }
    }

    /// TimeoutProtoDisplays: маха записите, по-стари от 30 минути.
    public func timeout(now: Int = ProtoDisplayList.currentTime()) {
        protoDisplays.removeAll { $0.date < now - protoTimeout }
    }

    /// NewProtoDisplay: първо изчиства изтеклите, после добавя най-отпред.
    @discardableResult
    public func new(address: NetAddress, displayNumber: UInt16, connectionType: UInt16,
                    connectionAddress: [UInt8], sessionID: UInt32,
                    now: Int = ProtoDisplayList.currentTime()) -> ProtoDisplay {
        timeout(now: now)
        let p = ProtoDisplay(address: address, date: now, displayNumber: displayNumber,
                             connectionType: connectionType,
                             connectionAddress: connectionAddress, sessionID: sessionID)
        protoDisplays.insert(p, at: 0)
        return p
    }

    /// DisposeProtoDisplay: true, ако е бил в списъка.
    @discardableResult
    public func dispose(_ pdpy: ProtoDisplay) -> Bool {
        guard let i = protoDisplays.firstIndex(where: { $0 === pdpy }) else { return false }
        protoDisplays.remove(at: i)
        return true
    }
}
