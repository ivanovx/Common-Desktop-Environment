import Foundation

/// `~/.dt/welcome`: whether the window was shown, and whether it shall come
/// at every login. Without the file it is the first login.
public struct WelcomeState {
    public let path: String

    public init(path: String) { self.path = path }
    public init(home: String) { self.init(path: home + "/.dt/welcome") }

    private var text: String? { try? String(contentsOfFile: path, encoding: .utf8) }

    public var showsAlways: Bool { text?.trimmingCharacters(in: .whitespacesAndNewlines) == "always" }
    public var showsAtLogin: Bool { text == nil || showsAlways }

    public func save(always: Bool) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try (always ? "always\n" : "shown\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
