// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public protocol PasswordHasher {
    /// crypt(3); nil при грешка
    func crypt(_ password: String, salt: String) -> String?
}
