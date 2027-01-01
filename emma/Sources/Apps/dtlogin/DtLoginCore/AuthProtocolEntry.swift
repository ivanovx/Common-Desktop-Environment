// Порт на dtlogin/auth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public struct AuthProtocolEntry {
    public var name: [UInt8]
    public var getAuth: () throws -> XAuth
    /// Само за протоколи, които имат отделен XDMCP вариант (XDM-AUTHORIZATION-1).
    public var getXdmcpAuth: ((ProtoDisplay) -> Void)?

    public init(name: [UInt8], getAuth: @escaping () throws -> XAuth,
                getXdmcpAuth: ((ProtoDisplay) -> Void)? = nil) {
        self.name = name
        self.getAuth = getAuth
        self.getXdmcpAuth = getXdmcpAuth
    }

    public static let mitMagicCookieName = Array("MIT-MAGIC-COOKIE-1".utf8)

    public static var mitMagicCookie: AuthProtocolEntry {
        AuthProtocolEntry(name: mitMagicCookieName) { try MitAuth.makeAuth(name: mitMagicCookieName) }
    }
}
