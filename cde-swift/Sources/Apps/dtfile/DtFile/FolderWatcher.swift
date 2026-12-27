import CX11
import DtFileCore
import Foundation

/// Tells when something changes in a set of folders: inotify on Linux,
/// kqueue (one descriptor per folder) on the BSDs.
final class FolderWatcher {
    private let descriptor: Int32
    /// The inotify watch, or the open folder kqueue watches.
    private var watches: [String: Int32] = [:]
    private unowned let context: AppContext
    private var timer: Int?
    private let changed: () -> Void

    /// `changed` runs once per burst of changes.
    init(context: AppContext, changed: @escaping () -> Void) {
        self.context = context
        self.changed = changed
        #if os(Linux)
        descriptor = inotify_init1(Int32(IN_NONBLOCK | IN_CLOEXEC))
        #else
        descriptor = kqueue()
        if descriptor >= 0 { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }
        #endif
        guard descriptor >= 0 else { return }
        context.watch(descriptor) { [weak self] in self?.drain() }
    }

    deinit {
        #if !os(Linux)
        watches.values.forEach { close($0) }
        #endif
    }

    var isWorking: Bool { descriptor >= 0 && !watches.isEmpty }

    /// The folder is not watched, or lies on a network file system, where the
    /// kernel does not see what other machines change. kqueue also tells only
    /// of files that come, go and get another name, not of new contents.
    func missesChanges(in path: String) -> Bool {
        #if os(Linux)
        !isWorking || watches[path] == nil || RemoteFolders.isRemote(path)
        #else
        true
        #endif
    }

    func watch(_ directories: [String]) {
        guard descriptor >= 0 else { return }
        for (path, watch) in watches where !directories.contains(path) {
            #if os(Linux)
            inotify_rm_watch(descriptor, watch)
            #else
            close(watch)  // kqueue forgets a closed descriptor
            #endif
            watches[path] = nil
        }
        #if os(Linux)
        let mask = UInt32(IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO | IN_CLOSE_WRITE | IN_ATTRIB
            | IN_DELETE_SELF | IN_MOVE_SELF)
        for path in directories where watches[path] == nil {
            let watch = inotify_add_watch(descriptor, path, mask)
            if watch >= 0 { watches[path] = watch }
        }
        #else
        for path in directories where watches[path] == nil {
            let folder = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard folder >= 0 else { continue }
            if cde_kqueue_watch_folder(descriptor, folder) == 0 {
                watches[path] = folder
            } else {
                close(folder)
            }
        }
        #endif
    }

    private func drain() {
        #if os(Linux)
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while read(descriptor, &buffer, buffer.count) > 0 {}
        #else
        cde_kqueue_drain(descriptor)
        #endif
        guard timer == nil else { return }
        timer = context.after(0.12) { [weak self] in
            self?.timer = nil
            self?.changed()
        }
    }
}
