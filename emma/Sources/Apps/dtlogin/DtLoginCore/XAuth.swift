// Порт на dtlogin/mitauth.c.
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).

/// Запис за Xauthority файл (като Xauth от libXau).
public struct XAuth: Equatable {
    public var family: UInt16
    public var address: [UInt8]
    public var number: [UInt8]
    public var name: [UInt8]
    public var data: [UInt8]
}
