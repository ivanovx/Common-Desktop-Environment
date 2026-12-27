// Порт на dtlogin/reset.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

import Dispatch

final class Flag: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dtlogin.flag")
    private var value = false

    /// Връща предишната стойност и вдига флага.
    func testAndSet() -> Bool {
        queue.sync { let old = value; value = true; return old }
    }
    func clear() { queue.sync { value = false } }
}
