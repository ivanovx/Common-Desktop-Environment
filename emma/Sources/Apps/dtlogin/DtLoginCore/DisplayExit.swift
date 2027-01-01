// Порт на dtlogin/dm.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

/// Кодове на изход на процеса за дисплея (dm.h; последните два са нови)
public enum DisplayExit {
    public static let obeySession: Int32 = 0
    public static let remanage: Int32 = 1
    public static let unmanage: Int32 = 2
    public static let reserver: Int32 = 3
    public static let openFailed: Int32 = 4
    public static let suspend: Int32 = 5
    public static let shutdown: Int32 = 6
    public static let reboot: Int32 = 7
}
