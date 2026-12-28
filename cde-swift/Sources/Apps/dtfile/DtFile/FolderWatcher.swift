import DtFileCore
import MotifX11

/// Tells a view when something changes in its folders.
final class FolderWatcher {
    private let folders = FolderWatch()
    private weak var context: AppContext?
    private var timer: Int?
    private let changed: () -> Void

    /// `changed` runs once per burst of changes.
    init(context: AppContext, changed: @escaping () -> Void) {
        self.context = context
        self.changed = changed
        guard folders.fileDescriptor >= 0 else { return }
        context.watch(folders.fileDescriptor) { [weak self] in self?.drain() }
    }

    deinit { context?.unwatch(folders.fileDescriptor) }

    var isWorking: Bool { !folders.isEmpty }

    /// The folder is not watched, or lies on a network file system, where the
    /// kernel does not see what other machines change. kqueue also tells only
    /// of files that come, go and get another name, not of new contents.
    func missesChanges(in path: String) -> Bool {
        #if os(Linux)
        !folders.isWatching(path) || RemoteFolders.isRemote(path)
        #else
        true
        #endif
    }

    func watch(_ directories: [String]) { folders.watch(directories) }

    private func drain() {
        folders.drain()
        guard timer == nil else { return }
        timer = context?.after(0.12) { [weak self] in
            self?.timer = nil
            self?.changed()
        }
    }
}
