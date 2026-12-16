// Порт на dtlogin/mitauth.c (MIT-MAGIC-COOKIE-1)
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).
//
// MitInitAuth() не е портната: пазеше името в статична променлива,
// която MitGetAuth() никога не четеше.

/// Запис за Xauthority файл (като Xauth от libXau).
public struct XAuth: Equatable {
    public var family: UInt16
    public var address: [UInt8]
    public var number: [UInt8]
    public var name: [UInt8]
    public var data: [UInt8]
}

public enum MitAuth {
    /// Байтове данни в бисквитката.
    public static let dataLength = 16

    /// MitGetAuth: запис за всички хостове (FamilyWild) с нова случайна бисквитка.
    public static func makeAuth(name: [UInt8]) throws -> XAuth {
        XAuth(
            family: UInt16(XFamily.wild),
            address: [],
            number: [],
            name: name,
            data: try generateAuthData(count: dataLength)
        )
    }
}
