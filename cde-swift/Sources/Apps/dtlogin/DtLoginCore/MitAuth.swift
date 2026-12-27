// Порт на dtlogin/mitauth.c (MIT-MAGIC-COOKIE-1)
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).
//
// MitInitAuth() не е портната: пазеше името в статична променлива,
// която MitGetAuth() никога не четеше.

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
