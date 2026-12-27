// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public protocol Authenticator {
    /// Authenticate(d, name, passwd, &msg)
    func authenticate(display d: ManagedDisplay, name: String?, password: String?) -> LoginResult
}
