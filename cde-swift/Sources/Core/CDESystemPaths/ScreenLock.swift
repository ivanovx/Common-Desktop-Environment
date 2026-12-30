/// How the program that locks the screen ends, for the session manager
/// that has started it.
public enum ScreenLock: Int32, Sendable {
    /// The user gave the password.
    case unlocked = 0
    /// Nothing was locked: nobody could unlock it again. With any other
    /// status the program has failed, and the screen must stay locked.
    case unavailable = 3

    public static let program = "dtlock"
}
