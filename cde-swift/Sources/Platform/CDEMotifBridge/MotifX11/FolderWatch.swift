import CX11
#if canImport(Glibc)
import Glibc
#endif

/// The kernel's notice that something changed in a set of folders: inotify
/// on Linux, kqueue (one descriptor per folder) on the BSDs. Costs nothing
/// while nothing changes.
///
/// `fileDescriptor` becomes readable after a change; take it out of the
/// event loop before the watch goes away, which closes it.
public final class FolderWatch {
    /// Negative when the kernel gave none.
    public let fileDescriptor: Int32
    /// The inotify watch, or the open folder kqueue watches.
    private var watches: [String: Int32] = [:]

    public init() {
        #if os(Linux)
        fileDescriptor = inotify_init1(Int32(IN_NONBLOCK | IN_CLOEXEC))
        #else
        fileDescriptor = kqueue()
        if fileDescriptor >= 0 { _ = fcntl(fileDescriptor, F_SETFD, FD_CLOEXEC) }
        #endif
    }

    deinit {
        #if !os(Linux)
        watches.values.forEach { _ = close($0) }
        #endif
        if fileDescriptor >= 0 { close(fileDescriptor) }
    }

    public var isEmpty: Bool { watches.isEmpty }

    public func isWatching(_ path: String) -> Bool { watches[path] != nil }

    /// Watches exactly `folders`; those that cannot be opened are left out.
    /// A folder that was replaced by another one is watched anew.
    public func watch(_ folders: [String]) {
        guard fileDescriptor >= 0 else { return }
        let wanted = Set(folders)
        for path in watches.keys where !wanted.contains(path) { forget(path) }
        wanted.forEach(add)
    }

    /// Takes the waiting notices, so that `fileDescriptor` is quiet again.
    public func drain() {
        #if os(Linux)
        withUnsafeTemporaryAllocation(byteCount: 16_384, alignment: 8) { buffer in
            while read(fileDescriptor, buffer.baseAddress, buffer.count) > 0 {}
        }
        #else
        cde_kqueue_drain(fileDescriptor)
        #endif
    }

    #if os(Linux)
    private func add(_ path: String) {
        let mask = UInt32(IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO | IN_CLOSE_WRITE | IN_ATTRIB
            | IN_DELETE_SELF | IN_MOVE_SELF)
        // The same folder gets the watch it already has.
        let watch = inotify_add_watch(fileDescriptor, path, mask)
        if let old = watches[path], old != watch { forget(path) }
        if watch >= 0 { watches[path] = watch }
    }

    private func forget(_ path: String) {
        // Two paths of one folder share a watch.
        guard let watch = watches.removeValue(forKey: path), !watches.values.contains(watch) else { return }
        inotify_rm_watch(fileDescriptor, watch)
    }
    #else
    private func add(_ path: String) {
        if let old = watches[path] {
            if Self.isFolder(old, at: path) { return }
            forget(path)
        }
        let folder = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard folder >= 0 else { return }
        if cde_kqueue_watch_folder(fileDescriptor, folder) == 0 {
            watches[path] = folder
        } else {
            close(folder)
        }
    }

    private func forget(_ path: String) {
        // kqueue forgets a closed descriptor.
        if let folder = watches.removeValue(forKey: path) { close(folder) }
    }

    private static func isFolder(_ descriptor: Int32, at path: String) -> Bool {
        var opened = stat(), present = stat()
        return fstat(descriptor, &opened) == 0 && stat(path, &present) == 0
            && opened.st_ino == present.st_ino && opened.st_dev == present.st_dev
    }
    #endif
}
