import Foundation

/// Paste and drop: puts files and folders into a directory.
///
/// Nothing is ever overwritten or merged: when the name is taken, the
/// incoming item gets a free one (`name_1`).
public enum FileTransfer {
    public enum Mode: String, Sendable { case copy, move, link }

    public struct Result: Equatable, Sendable {
        /// New paths, in the order of the sources.
        public var created: [String] = []
        public var errors: [String] = []
        public init() {}
    }

    public static func perform(_ sources: [String], into directory: String, mode: Mode) -> Result {
        var result = Result()
        let target = (directory as NSString).standardizingPath
        for item in sources {
            let source = (item as NSString).standardizingPath
            let name = (source as NSString).lastPathComponent
            let parent = (source as NSString).deletingLastPathComponent
            if source == "/" || name.isEmpty { continue }
            var status = stat()
            guard lstat(source, &status) == 0 else {
                result.errors.append("\(name): \(String(cString: strerror(errno)))")
                continue
            }
            let samePlace = same(parent, target)
            // Moving something to where it already is changes nothing.
            if mode == .move && samePlace { continue }
            if mode != .link, status.st_mode & S_IFMT == S_IFDIR, contains(source, target) {
                result.errors.append("\(name): a folder cannot be placed inside itself")
                continue
            }
            let destination = FileOps.freePath(in: target, name: name)
            if mode == .link {
                if symlink(source, destination) == 0 {
                    result.created.append(destination)
                } else {
                    result.errors.append("\(name): \(String(cString: strerror(errno)))")
                }
                continue
            }
            var options = SyncOptions()
            options.dontDelete = true
            options.move = mode == .move
            let report = SyncEngine(options: options).run(from: source, to: destination)
            if report.ok { result.created.append(destination) } else { result.errors += report.errors }
        }
        return result
    }

    /// Identity by device and inode, so links and `..` do not fool it.
    private static func same(_ a: String, _ b: String) -> Bool {
        var first = stat(), second = stat()
        guard stat(a, &first) == 0, stat(b, &second) == 0 else { return a == b }
        return first.st_dev == second.st_dev && first.st_ino == second.st_ino
    }

    /// Is `directory` the folder `ancestor` or somewhere below it?
    private static func contains(_ ancestor: String, _ directory: String) -> Bool {
        guard let resolved = realpath(directory, nil) else { return false }
        defer { free(resolved) }
        var current = String(cString: resolved)
        while true {
            if same(ancestor, current) { return true }
            if current == "/" || current.isEmpty { return false }
            current = (current as NSString).deletingLastPathComponent
        }
    }
}
