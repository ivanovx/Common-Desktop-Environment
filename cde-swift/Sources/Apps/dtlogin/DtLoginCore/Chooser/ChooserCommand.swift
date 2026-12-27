// Порт на dtlogin/choose.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public struct ChooserCommand: Equatable {
    public var argv: [String]
    public var environment: ProcessEnvironment
}
