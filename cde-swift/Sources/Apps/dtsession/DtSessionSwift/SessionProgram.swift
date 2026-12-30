/// A program that the session starts and watches.
struct SessionProgram {
    /// What the messages call it.
    var name: String
    var command: [String]
    /// The session ends with this program.
    var endsSession = false
    var workingDirectory: String?
    /// The XSMP client ID that it had in the saved session.
    var clientID: String?
    /// "NAME=value", over the environment of the session.
    var environment: [String] = []
    /// With the exit status, on a thread of its own.
    var ended: (Int32) -> Void = { _ in }
}
