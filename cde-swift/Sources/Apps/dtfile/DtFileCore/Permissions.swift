public struct Permissions: Equatable, Sendable {
    public var ownerRead = false, ownerWrite = false, ownerExecute = false
    public var groupRead = false, groupWrite = false, groupExecute = false
    public var otherRead = false, otherWrite = false, otherExecute = false
    public var setUID = false, setGID = false, sticky = false

    public init() {}
    public init(mode: UInt16) {
        let m = Int(mode)
        ownerRead = m & 0o400 != 0; ownerWrite = m & 0o200 != 0; ownerExecute = m & 0o100 != 0
        groupRead = m & 0o040 != 0; groupWrite = m & 0o020 != 0; groupExecute = m & 0o010 != 0
        otherRead = m & 0o004 != 0; otherWrite = m & 0o002 != 0; otherExecute = m & 0o001 != 0
        setUID = m & 0o4000 != 0; setGID = m & 0o2000 != 0; sticky = m & 0o1000 != 0
    }

    public var mode: UInt16 {
        var m = 0
        if ownerRead { m |= 0o400 }; if ownerWrite { m |= 0o200 }; if ownerExecute { m |= 0o100 }
        if groupRead { m |= 0o040 }; if groupWrite { m |= 0o020 }; if groupExecute { m |= 0o010 }
        if otherRead { m |= 0o004 }; if otherWrite { m |= 0o002 }; if otherExecute { m |= 0o001 }
        if setUID { m |= 0o4000 }; if setGID { m |= 0o2000 }; if sticky { m |= 0o1000 }
        return UInt16(m)
    }
}
