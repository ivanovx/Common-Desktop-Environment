import Foundation

public enum FileOps {
    public struct OpError: Error, CustomStringConvertible {
        public var description: String
    }

    public static func setPermissions(_ p: Permissions, at path: String) throws {
        guard chmod(path, mode_t(p.mode)) == 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
    }

    public static func makeDirectory(_ path: String) throws {
        guard mkdir(path, 0o755) == 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
    }

    /// Създава празен файл; съществуващ файл никога не се пипа (O_EXCL).
    public static func makeFile(_ path: String) throws {
        let descriptor = open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
        close(descriptor)
    }

    /// `directory/name`, а при заето име – `name_1`, `name_2`, ...
    public static func freePath(in directory: String, name: String) -> String {
        let path = (directory as NSString).appendingPathComponent(name)
        var st = stat()
        return lstat(path, &st) == 0 ? SyncEngine.generateNewPath(path) : path
    }

    /// Преименуване в същата папка; отказва, ако името съдържа '/' или целта съществува.
    @discardableResult
    public static func rename(_ path: String, to newName: String) throws -> String {
        guard !newName.isEmpty, !newName.contains("/") else { throw OpError(description: "невалидно име: \(newName)") }
        let dest = ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(newName)
        var st = stat()
        if lstat(dest, &st) == 0 { throw OpError(description: "\(dest) вече съществува") }
        guard Foundation.rename(path, dest) == 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
        return dest
    }
}
