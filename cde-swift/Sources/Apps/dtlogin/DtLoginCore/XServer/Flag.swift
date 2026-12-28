// Порт на dtlogin/reset.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

import CDEWork

final class Flag: @unchecked Sendable {
    private let lock = Lock()
    private var value = false

    /// Връща предишната стойност и вдига флага.
    func testAndSet() -> Bool {
        lock.withLock {
            defer { value = true }
            return value
        }
    }
    func clear() { lock.withLock { value = false } }
}
