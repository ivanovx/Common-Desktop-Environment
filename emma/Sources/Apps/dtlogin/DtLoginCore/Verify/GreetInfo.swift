// Порт на dtlogin/verify.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public struct GreetInfo {
    public var name: String
    public var password: String?
    public var string: String?
    public init(name: String, password: String? = nil, string: String? = nil) {
        self.name = name; self.password = password; self.string = string
    }
}
