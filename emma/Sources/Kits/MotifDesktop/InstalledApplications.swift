import EDSWork
import DtPanelCore
import MotifX11

/// The applications for the menus, as they are installed now.
///
/// Reads the .desktop files on a worker thread and watches their folders, so
/// that a program installed or removed while the desktop runs comes into the
/// menu or leaves it by itself. Belongs to the X thread.
public final class InstalledApplications {
    public private(set) var groups: [DesktopApplicationGroup] = []
    /// `groups` changed, also after the first reading.
    public var changed: () -> Void = {}
    /// Told about the files that cannot be read.
    public var report: (String) -> Void = { _ in }

    /// A package manager writes many files: read once it is quiet.
    private static let settlingTime = 1.5

    private let catalog: DesktopApplicationCatalog
    private let scheduler: TimerScheduler
    private let mailbox: MainThreadMailbox
    private let watch = FolderWatch()
    private var folders: DesktopApplicationFolders?
    private var isReading = false
    private var changedWhileReading = false

    public init(catalog: DesktopApplicationCatalog = DesktopApplicationCatalog(), scheduler: TimerScheduler,
                mailbox: MainThreadMailbox) {
        self.catalog = catalog
        self.scheduler = scheduler
        self.mailbox = mailbox
    }

    /// For the event loop of the program; nil when folders cannot be watched.
    public var source: X11EventLoop.Source? {
        guard watch.fileDescriptor >= 0 else { return nil }
        return X11EventLoop.Source(fileDescriptor: watch.fileDescriptor) { [weak self] in
            guard let self else { return false }
            watch.drain()
            refreshSoon()
            return true
        }
    }

    /// Reads the applications, unless nothing changed since the last time.
    public func refresh() {
        guard !isReading else {
            changedWhileReading = true
            return
        }
        isReading = true
        let catalog = catalog, mailbox = mailbox, known = folders
        BackgroundWork.run { [weak self] in
            let found = catalog.folders()
            mailbox.post {
                if found == known { self?.finish() } else { self?.read(found) }
            }
        }
    }

    private func refreshSoon() {
        scheduler.schedule("applications", after: Self.settlingTime) { [weak self] in self?.refresh() }
    }

    /// Watches first and reads then, so no change falls between the two.
    private func read(_ found: DesktopApplicationFolders) {
        folders = found
        watch.watch(found.watched)
        let catalog = catalog, mailbox = mailbox
        BackgroundWork.run { [weak self] in
            var diagnostics: [String] = []
            let groups = catalog.load(diagnostics: &diagnostics)
            let isCurrent = catalog.folders() == found
            mailbox.post {
                guard let self else { return }
                diagnostics.forEach(self.report)
                if !isCurrent { self.changedWhileReading = true }
                if groups != self.groups {
                    self.groups = groups
                    self.changed()
                }
                self.finish()
            }
        }
    }

    private func finish() {
        isReading = false
        guard changedWhileReading else { return }
        changedWhileReading = false
        refreshSoon()
    }
}
