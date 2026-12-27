// Порт на dtlogin/vgproto.h.
// Оригинал: (c) 1987-1989 Hewlett-Packard, LGPL-2.0-or-later (производно произведение).

/// Номерата на въпросите (`id` на challenge). Всичко друго е въпрос на PAM модул
/// и екранът показва текста му.
public enum GreeterPrompt {
    public static let login: UInt16 = 1
    public static let password: UInt16 = 2
    public static let other: UInt16 = 3
}
