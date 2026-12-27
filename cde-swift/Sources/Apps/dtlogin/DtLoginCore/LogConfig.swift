// Порт на dtlogin/error.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public struct LogConfig {
    /// errorLogFile от resource.c
    public var errorLogFile: String?
    /// errorLogSize: под 1024 е в КБ, иначе в байтове. Таванът е 200 КБ.
    /// (Подравни стойността по подразбиране с resource.c, когато се портне.)
    public var errorLogSize: Int
    /// timeZone от resource.c, става TZ за timestamp-овете
    public var timeZone: String?
    /// debugLevel: над 0 включва Debug()
    public var debugLevel: Int

    public init(errorLogFile: String? = nil, errorLogSize: Int = 50,
                timeZone: String? = nil, debugLevel: Int = 0) {
        self.errorLogFile = errorLogFile
        self.errorLogSize = errorLogSize
        self.timeZone = timeZone
        self.debugLevel = debugLevel
    }
}
