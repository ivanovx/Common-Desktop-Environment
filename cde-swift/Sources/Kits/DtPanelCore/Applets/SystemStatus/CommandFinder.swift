import Foundation

public enum CommandFinder {
    /// The full path of `name` on `path`, nil when it is not installed.
    public static func find(_ name: String, path: String = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin") -> String? {
        func runnable(_ file: String) -> Bool {
            var info = stat()
            return access(file, X_OK) == 0 && stat(file, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
        }
        if name.hasPrefix("/") { return runnable(name) ? name : nil }
        let directories = path.components(separatedBy: ":") + ["/usr/sbin", "/sbin", "/usr/local/bin"]
        for directory in directories where !directory.isEmpty {
            let candidate = directory + "/" + name
            if runnable(candidate) { return candidate }
        }
        return nil
    }

    /// The first of `commands` whose program is installed.
    public static func first(_ commands: [[String]]) -> [String]? {
        commands.first { $0.first.flatMap { find($0) } != nil }
    }
}
