import Foundation

/// The user's home directory. `homeDirectoryForCurrentUser` reads the password
/// database on Linux and ignores $HOME, unlike the C programs of CDE.
public enum UserHome {
    public static var path: String {
        if let home = ProcessInfo.processInfo.environment["HOME"], home.hasPrefix("/") { return home }
        return FileManager.default.homeDirectoryForCurrentUser.path
    }

    public static var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
}
