// Порт на dtlogin/auth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

struct OpenedFiles {
    var oldBytes: [UInt8]?
    var newFd: Int32
    var newName: String
}
