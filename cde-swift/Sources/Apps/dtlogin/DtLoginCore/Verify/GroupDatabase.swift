// Порт на dtlogin/verify.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public protocol GroupDatabase {
    /// setgrent/getgrent/endgrent
    func allGroups() -> [GroupEntry]
}
