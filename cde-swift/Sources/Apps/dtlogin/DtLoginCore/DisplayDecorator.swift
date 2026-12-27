// Порт на dtlogin/session.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

/// Каквото процесът за дисплея прави направо с X сървъра.
public protocol DisplayDecorator {
    /// Черен фон и курсор-часовник, докато се появи екранът.
    func showBusy()
}
