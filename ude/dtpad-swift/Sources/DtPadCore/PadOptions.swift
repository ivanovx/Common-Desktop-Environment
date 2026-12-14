import Foundation

/// Командният ред и ресурсите на dtpad (main.c: `option_list` и `resources`).
public struct PadOptions: Equatable, Sendable {
    public var statusLine = false
    public var wrapToFit = false
    public var overstrike = false
    public var saveOnClose = false
    public var missingFileWarning = false
    public var readOnlyWarning = true
    public var nameChange = true
    public var viewOnly = false
    public var workspaceList: String?
    public var session: String?
    public var standAlone = false
    public var blocking = true
    public var server = false
    public var exitOnLastClose = false
    /// Последният аргумент, ако не е опция (main.c: `fileName = argv[argc - 1]`).
    public var fileName: String?

    public init() {}

    public enum ParseError: Error, Equatable {
        case badOption(String)
        case missingValue(String)
    }

    public static func parse(_ args: [String]) throws -> PadOptions {
        var o = PadOptions()
        var i = 0
        while i < args.count {
            let a = args[i]
            switch a {
            case "-statusLine": o.statusLine = true
            case "-wrapToFit": o.wrapToFit = true
            case "-overstrike": o.overstrike = true
            case "-saveOnClose": o.saveOnClose = true
            case "-missingFileWarning": o.missingFileWarning = true
            case "-noReadOnlyWarning": o.readOnlyWarning = false
            case "-noNameChange": o.nameChange = false
            case "-viewOnly": o.viewOnly = true
            case "-standAlone": o.standAlone = true
            case "-noBlocking": o.blocking = false
            case "-server": o.server = true
            case "-exitOnLastClose": o.exitOnLastClose = true
            case "-workspaceList", "-session":
                guard i + 1 < args.count else { throw ParseError.missingValue(a) }
                i += 1
                if a == "-session" { o.session = args[i] } else { o.workspaceList = args[i] }
            default:
                // main.c: аргумент, започващ с '-', който не е познат, е грешка; иначе е име на файл.
                if a.hasPrefix("-") && a.count > 1 { throw ParseError.badOption(a) }
                o.fileName = a
            }
            i += 1
        }
        return o
    }

    /// Текстът от `Usage()` (message catalog 7,9 и 7,10).
    public static func usage(badOption: String, program: String) -> String {
        """
        '\(badOption)' is a bad option.
        Usage: \(program)...
           -saveOnClose
        \tDtpad automatically and silently saves the current text when there
        \tare unsaved changes and the Text Editor is closed.

           -missingFileWarning
        \tPosts a warning dialog whenever a file name is specified and
        \tthe file dones not exist or cannot be accessed.

           -noReadOnlyWarning
        \tDisables the warning dialog posted whenever a file is
        \tspecified for which the user does not have write permission.

           -noNameChange
        \tIndicates that the default file name associated with the
        \tcurrent text is not to change when the text is saved under a
        \tname different than what it was read in under.

           -viewOnly
        \tDisallows editing of text in the edit window, essentially
        \tturning the Text Editor into a Text Viewer.

           -statusLine
        \tDisplays a status line at the bottom of the edit window.  The
        \tstatus line shows the line number of the line where the text
        \tcursor is currently positioned.

           -wrapToFit
        \tInitially turns on wrap-to-fit mode.

           -workspaceList WorkspaceList
        \tDisplays the edit window for the current invocation of the
        \tText Editor in the specified workspace or workspaces.

           -session SessionFile
        \tRestores the Text Editor to all text editing windows and
        \tsettings that were in effect at a previous CDE shutdown.  All
        \tother command-line options are ignored when this option is
        \tspecified.

           -standAlone
        \tForces the current invocation of the Text Editor to do its
        \town text processing in its own window, independent of the
        \tText Editor server.

           -noBlocking
        \tTerminates the Text Editor requestor process as soon as the
        \tText Editor server determines that it can handle the
        \trequestor's edit request.

           -server
        \tForces a Text Editor server to be started up (if one is not
        \talready running) to process all subsequent edit requests for
        \tthe display.

           -exitOnLastClose
        \tSpecifies that the Text Editor server process is to terminate
        \twhen the last edit window for the display is closed.  It
        \tshould only be used with the -server option since it only
        \tapplies to the server process.

        See the dtpad man page for more details on any of these options.

        """
    }
}
