// Порт на разбора от dtlogin/file.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public struct XserverEntry: Equatable {
    public var name: String
    public var displayClass: String?
    public var typeName: String
    public var type: DisplayType
    public var gettyLine: String?
    public var argv: [String]
    public var pseudoUser: String?
}
