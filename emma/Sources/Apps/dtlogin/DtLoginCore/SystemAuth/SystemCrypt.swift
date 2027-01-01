// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public struct SystemCrypt: PasswordHasher {
    public init() {}
    public func crypt(_ password: String, salt: String) -> String? {
        guard let f = SystemLibc.crypt, let result = f(password, salt) else { return nil }
        return String(cString: result)
    }
}
