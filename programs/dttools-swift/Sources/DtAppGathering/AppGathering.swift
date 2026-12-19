// The directory behind the Application Manager (dtsearchpath/dtappg): links
// to everything on DTAPPSEARCHPATH, made again in every session.
//
// The program is installed setuid root, as only root can make directories in
// /var/dt. So this uses nothing but the C library, goes from directory to
// directory by descriptors without following links, and gives the privileges
// up for good before it looks at anything the user chose.

#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

public struct GatheringError: Error, CustomStringConvertible {
    public var description: String
    init(_ what: String) { description = what + ": " + String(cString: strerror(errno)) }
    init(text: String) { description = text }
}

public enum AppGathering {
    public static let sharedSession = "generic-display-0"

    /// The name of the session's directory. It must stay one directory.
    public static func sessionName(_ name: String?) -> String {
        guard let name, !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return sharedSession }
        return name
    }

    // MARK: - with privileges

    /// Makes the directories of the session and gives them to the user.
    /// `user` is nil when the program has no privileges.
    public static func prepare(top: String, session: String, user: uid_t?, group: gid_t) throws {
        for parents in [["appconfig", "appmanager"], ["tmp"]] {
            var directory = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            defer { close(directory) }
            guard directory >= 0 else { throw GatheringError("/") }
            func enter(_ inner: Int32) {
                close(directory)
                directory = inner
            }
            for name in top.split(separator: "/").map(String.init) {
                // The administrator may have made these links.
                let inner = openat(directory, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
                if inner < 0, errno != ENOENT { throw GatheringError(top) }
                enter(inner >= 0 ? inner : try directoryInside(directory, name, isOurs: user != nil))
            }
            for name in parents { enter(try directoryInside(directory, name, isOurs: user != nil)) }
            enter(try directoryInside(directory, session, isOurs: false))

            guard let user else { continue }
            var status = stat()
            guard fstat(directory, &status) == 0 else { throw GatheringError(session) }
            // Not somebody else's session; only the common one changes hands.
            guard status.st_uid == user || status.st_uid == geteuid() || session == sharedSession else {
                throw GatheringError(text: "\(session): belongs to another user")
            }
            guard fchown(directory, user, group) == 0, fchmod(directory, 0o755) == 0 else { throw GatheringError(session) }
        }
    }

    private static func directoryInside(_ directory: Int32, _ name: String, isOurs: Bool) throws -> Int32 {
        let isNew = mkdirat(directory, name, 0o755) == 0
        guard isNew || errno == EEXIST else { throw GatheringError(name) }
        let inner = openat(directory, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard inner >= 0 else { throw GatheringError(name) }
        if isNew, isOurs {
            // Like the C program; where there is no bin it stays root's.
            if let bin = getpwnam("bin") { _ = fchown(inner, bin.pointee.pw_uid, bin.pointee.pw_gid) }
            _ = fchmod(inner, 0o755)
        }
        return inner
    }

    /// From root to the user who started the program, with no way back.
    public static func dropPrivileges() throws {
        let user = getuid(), group = getgid()
        if geteuid() == 0 {
            guard setgid(group) == 0, setuid(user) == 0 else { throw GatheringError("setuid") }
        }
        guard geteuid() == user, getegid() == group, user == 0 || setuid(0) != 0 else {
            throw GatheringError(text: "the privileges could not be given up")
        }
    }

    // MARK: - as the user

    /// Fills `directory` with links to what is on the path. `factory` is
    /// the appmanager directory of the installation.
    public static func gather(into directory: String, path: String, language: String, factory: String,
                              retains: Bool) throws {
        guard chmod(directory, 0o755) == 0 else { throw GatheringError(directory) }
        clean(directory, retains: retains)
        var hasLanguage = false
        for element in path.split(separator: ":").map(String.init) {
            var source = element
            if let mark = languageMark(element) {
                guard language != "C" else { continue }
                source.replaceSubrange(mark, with: language)
                guard isDirectory(source) else { continue }
                if source.hasPrefix(factory + "/") { hasLanguage = true }
            } else if hasLanguage, source == factory + "/C" {
                // The same applications in another language.
                continue
            }
            for name in entries(of: source) {
                let target = source + "/" + name, link = directory + "/" + name
                var status = stat()
                guard stat(target, &status) == 0, [S_IFDIR, S_IFREG].contains(status.st_mode & S_IFMT) else { continue }
                // The first on the path wins.
                if symlink(target, link) != 0, errno != EEXIST { complain(GatheringError(link)) }
            }
        }
        // The Application Manager is for looking, not for writing.
        guard chmod(directory, 0o555) == 0 else { throw GatheringError(directory) }
    }

    /// Where `%L` is.
    private static func languageMark(_ path: String) -> Range<String.Index>? {
        path.indices.first { path[$0...].hasPrefix("%L") }.map { $0..<path.index($0, offsetBy: 2) }
    }

    private static func clean(_ directory: String, retains: Bool) {
        for name in entries(of: directory) {
            let path = directory + "/" + name
            var status = stat()
            let isDead = lstat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFLNK && stat(path, &status) != 0
            if !retains || isDead || name.hasPrefix(".~") { remove(path) }
        }
    }

    private static func remove(_ path: String) {
        var status = stat()
        guard lstat(path, &status) == 0 else { return }
        if status.st_mode & S_IFMT == S_IFDIR {
            _ = chmod(path, 0o700)
            entries(of: path).forEach { remove(path + "/" + $0) }
            if rmdir(path) != 0 { complain(GatheringError(path)) }
        } else if unlink(path) != 0 {
            complain(GatheringError(path))
        }
    }

    static func entries(of directory: String) -> [String] {
        guard let stream = opendir(directory) else { return [] }
        defer { closedir(stream) }
        var names: [String] = []
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
            }
            if name != ".", name != ".." { names.append(name) }
        }
        return names.sorted()
    }

    private static func isDirectory(_ path: String) -> Bool {
        var status = stat()
        return stat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR
    }

    public static func complain(_ error: Error) { fputs("dtappgather: \(error)\n", stderr) }
}
