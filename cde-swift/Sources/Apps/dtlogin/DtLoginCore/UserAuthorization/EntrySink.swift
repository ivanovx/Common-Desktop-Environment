// Порт на dtlogin/auth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

struct EntrySink {
    var fd: Int32?
    var saved: [XAuth] = []
    var written = 0

    mutating func write(_ a: XAuth) {
        if let fd = fd {
            let bytes = XauthFile.encode(a)
            if writeBytes(fd: fd, bytes) { written += bytes.count }
        }
        saved.append(a)
    }

    /// checkEntry: съвпадение по family, address, number и name (не и data)
    func contains(_ a: XAuth) -> Bool {
        saved.contains {
            $0.family == a.family && $0.address == a.address
                && $0.number == a.number && $0.name == a.name
        }
    }
}
