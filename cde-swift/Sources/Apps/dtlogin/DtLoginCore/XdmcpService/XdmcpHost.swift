// Порт на dtlogin/xdmcp.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

/// Функциите на dm.c и auth.c.
public protocol XdmcpHost: AnyObject {
    func startDisplay(_ d: ManagedDisplay)
    func stopDisplay(_ d: ManagedDisplay)
    func setProtoDisplayAuthorization(_ pdpy: ProtoDisplay, authorizationName: [UInt8])
}
