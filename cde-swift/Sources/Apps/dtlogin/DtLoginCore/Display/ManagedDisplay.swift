// Порт на dtlogin/dpylist.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public final class ManagedDisplay {
    // Xservers / XDMCP
    public var name: String
    public var displayClass: String?
    public var displayType = DisplayType(location: .local)
    public var argv: [String] = []

    // състояние
    public var status: DisplayStatus = .notRunning
    public var pid = -1
    public var serverPid = -1
    public var state: FileState = .newEntry
    public var startTries = 0

    // XDMCP
    public var sessionID: UInt32 = 0
    public var peer: NetAddress?
    public var from: NetAddress?
    public var displayNumber: UInt16 = 0
    public var useChooser = false
    public var clientAddr: [UInt8] = []
    public var connectionType: UInt16 = 0

    // автентикация и сесия
    public var clientAuthFile: String?
    public var authorizations: [XAuth] = []
    public var gettyLine: String?
    public var sessionType = 0

    private let sharedLanguage: SharedLanguage
    private var stored = DisplayResources()

    init?(name: String, displayClass: String?) {
        guard let lang = SharedLanguage() else { return nil }
        self.sharedLanguage = lang
        self.name = name
        self.displayClass = displayClass
    }

    /// Езикът (LANG) в споделената памет.
    public var language: String {
        get { sharedLanguage.value }
        set { sharedLanguage.value = newValue }
    }

    /// Ресурсите на дисплея; `language` винаги идва от споделената памет.
    public var resources: DisplayResources {
        get {
            var r = stored
            r.language = language
            return r
        }
        set {
            stored = newValue
            language = newValue.language
        }
    }
}
