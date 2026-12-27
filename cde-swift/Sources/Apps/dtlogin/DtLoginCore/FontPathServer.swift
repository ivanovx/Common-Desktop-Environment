// Порт на dtlogin/fontpath.c.
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).

/// Връзката със сървъра за шрифтове (в C: Xlib). Реализира се с libX11 по-късно.
public protocol FontPathServer {
    func fontPath() -> [String]?
    func setFontPath(_ paths: [String])
}
