// Порт на dtlogin/xdmcp.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public protocol HostResolver {
    func hostName(forIPv4 address: [UInt8]) -> String?
}
