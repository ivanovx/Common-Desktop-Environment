// Порт на dtlogin/protodpy.c
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// addressEqual() е NetAddress ==. Времето се подава отвън (по подразбиране time()),
// за да се тества срокът без чакане.

public let protoTimeout = 30 * 60   // PROTO_TIMEOUT: 30 минути

public final class ProtoDisplay {
    public let address: NetAddress
    public let date: Int
    public let displayNumber: UInt16
    public let connectionType: UInt16
    public let connectionAddress: [UInt8]
    public let sessionID: UInt32
    public var fileAuthorization: XAuth?
    public var xdmcpAuthorization: XAuth?
    public var authenticationName: [UInt8] = []
    public var authenticationData: [UInt8] = []
    /// XdmAuthKeyRec: 8 байта
    public var key = [UInt8](repeating: 0, count: 8)

    init(address: NetAddress, date: Int, displayNumber: UInt16, connectionType: UInt16,
         connectionAddress: [UInt8], sessionID: UInt32) {
        self.address = address
        self.date = date
        self.displayNumber = displayNumber
        self.connectionType = connectionType
        self.connectionAddress = connectionAddress
        self.sessionID = sessionID
    }
}
