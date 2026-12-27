// Strings with keywords in them: `dtpad %(File)Arg_1"File to edit:"%`
// (DtSvc ActionFind.c, ParseMessage and ValidKeyword).
public struct ActionKeyword: Equatable, Sendable {
    public enum Subject: Equatable, Sendable {
        case localHost, databaseHost, displayHost, sessionHost
        /// Every argument that no `Arg_n` before it has taken.
        case arguments
        case argument(Int)
        /// `%"Question"%`: only what the user answers.
        case answer
    }
    public var subject: Subject
    /// `(File)`: an absolute path that the command can open. `(String)`:
    /// the text as it was given.
    public var isFile: Bool
    public var prompt: String?
}
