// Порт на dtlogin/dm.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

/// Работата в процеса на дисплея, след fork(). Връща DisplayExit.
public protocol SessionRunner {
    func manageSession(_ d: ManagedDisplay) -> Int32
    func runChooser(_ d: ManagedDisplay) -> Int32
}
