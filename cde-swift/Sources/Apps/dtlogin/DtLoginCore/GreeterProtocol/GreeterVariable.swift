// Порт на dtlogin/vgproto.h.
// Оригинал: (c) 1987-1989 Hewlett-Packard, LGPL-2.0-or-later (производно произведение).

/// Променливите на средата, с които демонът настройва екрана. Първата група е
/// от vgproto.h, втората е нова.
public enum GreeterVariable {
    public static let grabServer = "GRABSERVER"
    public static let grabTimeout = "GRABTIMEOUT"
    public static let languageList = "LANGLIST"
    public static let location = "DTXSERVERLOCATION"
    public static let pingInterval = "PINGINTERVAL"
    public static let pingTimeout = "PINGTIMEOUT"

    public static let greeting = "DTGREET_GREETING"
    /// Редове "код=име": кодът е изходният код на екрана (Notify).
    public static let sessions = "DTGREET_SESSIONS"
    public static let showUsers = "DTGREET_SHOW_USERS"
    public static let allowShutdown = "DTGREET_ALLOW_SHUTDOWN"
    public static let showLanguage = "DTGREET_SHOW_LANGUAGE"
    public static let preferredScreen = "DTGREET_PREFERRED_SCREEN"
    /// Директорията с копието на тапета (виж BackgroundStore).
    public static let background = "DTGREET_BACKGROUND"
}
