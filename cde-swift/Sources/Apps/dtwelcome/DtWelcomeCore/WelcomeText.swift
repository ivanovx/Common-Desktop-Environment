/// The words of the welcome window.
public struct WelcomeText: Sendable {
    public var title: String
    public var introduction: [String]
    /// In the order of `WelcomeTopic.allCases`.
    public var topics: [(title: String, text: String)]
    public var swift: String
    public var trademark: String
    public var thanks: String
    public var showAgain: String
    public var close: String
    public var version: String

    public static let english = WelcomeText(
        title: "Welcome to Emma Desktop System",
        introduction: [
            "Emma Desktop System is a complete desktop for Linux and FreeBSD. It continues the Common Desktop Environment "
                + "(CDE), the classic desktop of the UNIX workstations, and is written anew in Swift.",
            "It is made to be light: a panel, windows, files, a terminal and an editor that stay quick on small and older "
                + "computers. Everything starts from the Launch button at the edge of the screen.",
        ],
        topics: [
            ("Files", "Folders, the trash and the icons of the desktop"), ("Terminal", "The command line"),
            ("Text editor", "Notes and text files"), ("Control Panel", "Keyboard, time, Wi-Fi, cursors, fonts"),
            ("Appearance", "Colors, backdrop, screen saver"), ("Applications", "All installed programs, by groups"),
        ],
        swift: "Written in Swift, the open source programming language from Apple.",
        trademark: "Swift and the Swift logo are trademarks of Apple Inc.",
        thanks: "With special thanks to the creators of CDE and to the project that opened it.",
        showAgain: "Show this window at every login", close: "Close", version: "Version")
}
