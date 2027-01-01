import Foundation

/// $HOME, as the C session manager uses it. On Linux
/// `homeDirectoryForCurrentUser` reads the password database instead.
func userHomeDirectory() -> URL {
    if let home = ProcessInfo.processInfo.environment["HOME"], home.hasPrefix("/") {
        return URL(fileURLWithPath: home, isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser
}
