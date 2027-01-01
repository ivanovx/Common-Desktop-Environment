// Порт на dtlogin/access.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public protocol HostAddressResolver {
    func ipv4Address(ofHost name: String) -> [UInt8]?
}
