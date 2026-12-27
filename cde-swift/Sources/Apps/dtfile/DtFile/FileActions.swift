import DesktopModel
import CDEFreedesktop
import CX11
import DtFileCore
import DtPanelCore
import Foundation
import MotifDesktop

/// File operations as the user sees them, shared by the desktop and the
/// file views: copying runs in the background, destructive ones ask first,
/// and every outcome is reported.
final class FileActions {
    unowned let context: AppContext
    let trash = TrashCan()
    let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()

    /// One-line result ("Moved to trash: 3").
    var report: (String) -> Void = { _ in }
    /// Files changed; the argument lists new paths, to be selected.
    var changed: ([String]) -> Void = { _ in }
    /// How a folder opens: in place (file view) or in a new window (desktop).
    var openFolder: (String) -> Void

    private let queue = DispatchQueue(label: "dtfile.operations", qos: .userInitiated)
    private var windows: [ToolWindow] = []

    init(context: AppContext) {
        self.context = context
        openFolder = { path in Self.launchFileManager(path) }
    }

    // MARK: Opening

    static func launchFileManager(_ path: String) {
        // Next to the running binary first: also right for a build that is
        // not installed.
        let own = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? Bundle.main.executablePath
        _ = DesktopLauncher.run([own ?? LaunchMenuModel.desktopBinary("dtfile"), "-dir", path])
    }

    func openTerminal(in directory: String) {
        launch([LaunchMenuModel.desktopBinary("dtterm")], directory: directory)
    }

    func open(_ entry: FileEntry) {
        if entry.isDirectory { return openFolder(entry.path) }
        if entry.type == .brokenLink { return report("Broken link: \(entry.linkTarget ?? entry.name)") }
        if let application = Self.application(entry) {
            if let error = DesktopLauncher.launch(application) { return fail("Cannot start \(application.name)", error) }
            return report("Starting \(application.name)")
        }
        let head = Self.head(of: entry.path)
        let isProgram = entry.type == .executable
        if isProgram, head.starts(with: [0x7F, 0x45, 0x4C, 0x46]) { // ELF
            return launch([entry.path], directory: (entry.path as NSString).deletingLastPathComponent)
        }
        if isProgram, head.starts(with: Array("#!".utf8)) {
            // A script may want to print or ask something.
            return launch([LaunchMenuModel.desktopBinary("dtterm"), "-e", entry.path],
                          directory: (entry.path as NSString).deletingLastPathComponent)
        }
        if Self.isText(head), !Self.richText.contains((entry.name as NSString).pathExtension.lowercased()) {
            return edit(entry.path)
        }
        openWithDefaultApplication(entry)
    }

    func edit(_ path: String) { launch([LaunchMenuModel.desktopBinary("dtpad"), path]) }

    /// The applications that open `entry`, the default one first.
    private static func applications(for entry: FileEntry) -> [DesktopEntry] {
        let types = MimeTypes()
        let type = types.type(ofName: entry.name) ?? (isText(head(of: entry.path)) ? "text/plain" : "application/octet-stream")
        return MimeApplications().applications(for: types.ancestry(type)).filter(\.takesFiles)
    }

    private func open(_ entry: FileEntry, with application: DesktopEntry) {
        if let error = DesktopLauncher.launch(DesktopApplicationParser.opening([entry.path], with: application)) {
            return fail("Cannot start \(application.name)", error)
        }
        report("Opening \(entry.name) with \(application.name)")
    }

    private func openWithDefaultApplication(_ entry: FileEntry) {
        if let application = Self.applications(for: entry).first { return open(entry, with: application) }
        // The desktop database does not know: xdg-open tries the browser too.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["xdg-open", entry.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let mailbox = context.mailbox
        process.terminationHandler = { [weak self] finished in
            guard finished.terminationStatus != 0 else { return }
            mailbox.post {
                self?.message("Cannot open “\(entry.name)”",
                              "No application is installed for this type of file.")
            }
        }
        do {
            try process.run()
            report("Opening \(entry.name)")
        } catch {
            fail("Cannot open \(entry.name)", error)
        }
    }

    private func launch(_ command: [String], directory: String? = nil) {
        let name = ((command.first ?? "") as NSString).lastPathComponent
        if let error = DesktopLauncher.run(command, directory: directory) { fail("Cannot start \(name)", error) }
    }

    /// Text formats that are looked at, not edited, when opened.
    private static let richText: Set<String> = ["html", "htm", "xhtml", "svg", "rtf", "ps", "eps"]

    private static func head(of path: String) -> [UInt8] {
        // A FIFO or device would block the whole desktop.
        var status = stat()
        guard stat(path, &status) == 0, status.st_mode & S_IFMT == S_IFREG,
              let file = FileHandle(forReadingAtPath: path) else { return [0] }
        defer { try? file.close() }
        return (try? file.read(upToCount: 4096)).flatMap { $0.map { Array($0) } } ?? []
    }

    private static func isText(_ bytes: [UInt8]) -> Bool {
        !bytes.contains { $0 < 0x20 && ![0x09, 0x0A, 0x0C, 0x0D, 0x1B].contains($0) }
    }

    /// The program behind a `.desktop` file, with its name and icon.
    static func application(_ entry: FileEntry) -> DesktopApplication? {
        guard !entry.isDirectory, entry.name.hasSuffix(".desktop"), entry.size < 1 << 20,
              let data = FileManager.default.contents(atPath: entry.path) else { return nil }
        return DesktopApplicationParser.parse(String(decoding: data, as: UTF8.self), id: entry.name,
                                              filePath: entry.path)
    }

    // MARK: Clipboard

    func copy(_ paths: [String], cut: Bool, time: Time) {
        guard !paths.isEmpty else { return }
        context.clipboard.put(FileClipboard(paths: paths, move: cut), time: time)
        report((cut ? "Cut: " : "Copied: ") + count(paths.count))
    }

    func paste(into directory: String, time: Time, link: Bool = false) {
        context.clipboard.get(time: time) { [weak self] files in
            guard let self else { return }
            guard let files else { return report("There are no files on the clipboard") }
            transfer(files.paths, into: directory, mode: link ? .link : files.move ? .move : .copy) { result in
                if files.move, !link, result.errors.isEmpty { self.context.clipboard.clear(time: time) }
            }
        }
    }

    func transfer(_ paths: [String], into directory: String, mode: FileTransfer.Mode,
                  completion: ((FileTransfer.Result) -> Void)? = nil) {
        report((mode == .move ? "Moving " : mode == .copy ? "Copying " : "Linking ") + count(paths.count) + "…")
        let mailbox = context.mailbox
        queue.async {
            let result = FileTransfer.perform(paths, into: directory, mode: mode)
            mailbox.post { [weak self] in
                guard let self else { return }
                completion?(result)
                changed(result.created)
                if result.errors.isEmpty {
                    report((mode == .move ? "Moved: " : mode == .copy ? "Copied: " : "Linked: ")
                        + count(result.created.count))
                } else {
                    message("Not everything could be \(mode == .move ? "moved" : "copied")",
                            result.errors.prefix(8).joined(separator: "\n"))
                }
            }
        }
    }

    // MARK: Creating and removing

    /// Returns the new folder, ready for renaming.
    func newFolder(in directory: String) -> String? {
        create { path in try FileOps.makeDirectory(path) } at: { FileOps.freePath(in: directory, name: "New Folder") }
    }

    func newFile(in directory: String) -> String? {
        create { path in try FileOps.makeFile(path) } at: { FileOps.freePath(in: directory, name: "New File.txt") }
    }

    private func create(_ body: (String) throws -> Void, at place: () -> String) -> String? {
        let path = place()
        do {
            try body(path)
            changed([path])
            return path
        } catch {
            fail("Cannot create it here", error)
            return nil
        }
    }

    /// Returns the new path.
    func rename(_ path: String, to name: String) -> String? {
        guard name != (path as NSString).lastPathComponent else { return path }
        do {
            let renamed = try FileOps.rename(path, to: name)
            changed([renamed])
            return renamed
        } catch {
            fail("Cannot rename “\((path as NSString).lastPathComponent)”", error)
            return nil
        }
    }

    func moveToTrash(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        do {
            let moved = try trash.trash(paths)
            report("Moved to trash: \(count(moved.count))")
        } catch {
            fail("Cannot move to the trash", error)
        }
        changed([])
    }

    /// `paths` are inside the trash folder.
    func restore(_ paths: [String]) {
        let names = Set(paths.map { ($0 as NSString).lastPathComponent })
        do {
            let items = try trash.items().filter { names.contains($0.internalName) }
            for item in items { try trash.restore(item) }
            report(items.isEmpty ? "The original place is not known" : "Restored: \(count(items.count))")
        } catch {
            fail("Cannot restore", error)
        }
        changed([])
    }

    func deleteForever(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let what = paths.count == 1 ? "“\((paths[0] as NSString).lastPathComponent)”" : count(paths.count)
        ask("Delete \(what) permanently?", "This cannot be undone.", confirm: "Delete") { [weak self] in
            self?.remove("Deleted: \(self?.count(paths.count) ?? "")") {
                for path in paths { try FileManager.default.removeItem(atPath: path) }
            }
        }
    }

    func emptyTrash() {
        guard !trash.isEmpty else { return report("The trash is empty") }
        ask("Empty the trash?", "Everything in it is deleted permanently.", confirm: "Empty Trash") { [weak self] in
            guard let self else { return }
            let home = trash.home
            remove("The trash is empty") { try TrashCan(home: home).empty() }
        }
    }

    /// Big folders take a while to delete, so this too runs off the X thread.
    private func remove(_ success: String, _ body: @escaping () throws -> Void) {
        let mailbox = context.mailbox
        queue.async {
            let outcome = Swift.Result { try body() }
            mailbox.post { [weak self] in
                guard let self else { return }
                changed([])
                switch outcome {
                case .success: report(success)
                case .failure(let error): fail("Cannot delete", error)
                }
            }
        }
    }

    // MARK: Windows

    func showProperties(_ paths: [String]) {
        for path in paths.prefix(8) {
            guard let entry = FileClassifier.entry(atPath: path) else { continue }
            show(PropertiesWindow(context: context, entry: entry, home: home) { [weak self] in self?.changed([]) })
        }
    }

    func chooseBackground() {
        if let open = windows.first(where: { $0 is BackgroundWindow }) { return open.raise() }
        show(BackgroundWindow(context: context, home: home))
    }

    func setBackground(_ path: String) {
        let file = DesktopSettings.defaultPath(home: home)
        var settings = DesktopSettings.load(from: file) ?? DesktopSettings()
        settings.wallpaper = path
        do {
            try settings.save(to: file)
            report("The background was changed")
        } catch {
            fail("Cannot change the background", error)
        }
    }

    func message(_ title: String, _ text: String) {
        show(MessageWindow(context: context, title: title, text: text, confirm: nil) {})
    }

    private func ask(_ title: String, _ text: String, confirm: String, action: @escaping () -> Void) {
        show(MessageWindow(context: context, title: title, text: text, confirm: confirm, action: action))
    }

    private func fail(_ what: String, _ error: Error) {
        report(what)
        message(what, (error as? CustomStringConvertible)?.description ?? error.localizedDescription)
    }

    private func show(_ window: ToolWindow) {
        windows.append(window)
        window.closed = { [weak self, unowned window] in self?.windows.removeAll { $0 === window } }
        window.show()
    }

    private func count(_ number: Int) -> String { number == 1 ? "1 item" : "\(number) items" }

    // MARK: Menus

    /// The right-click menu on files. `items` are the selected ones.
    func menu(for items: [FileEntry], time: Time, rename: @escaping (FileEntry) -> Void) -> [MenuItem] {
        let paths = items.map(\.path)
        guard let first = items.first else { return [] }
        let single = items.count == 1
        let isInTrash = paths.allSatisfy { ($0 as NSString).deletingLastPathComponent == trash.directory }
        let properties = MenuItem("Properties", icon: "document-properties", shortcut: "Alt+Enter") { [self] in
            showProperties(paths)
        }
        if isInTrash {
            return [
                MenuItem("Restore", icon: "edit-undo") { [self] in restore(paths) },
                MenuItem("Cut", icon: "edit-cut", shortcut: "Ctrl+X") { [self] in copy(paths, cut: true, time: time) },
                .separator,
                MenuItem("Delete Permanently", icon: "edit-delete", shortcut: "Shift+Del") { [self] in
                    deleteForever(paths)
                },
                .separator, properties,
            ]
        }
        var menu = [MenuItem("Open", icon: "document-open|Dtfolder", shortcut: "Enter") { [self] in
            items.prefix(16).forEach(open)
        }]
        if single, first.isDirectory {
            menu.append(MenuItem("Open in New Window", icon: "folder") { Self.launchFileManager(first.path) })
            menu.append(MenuItem("Open in Terminal", icon: "utilities-terminal|Dtterm") { [self] in
                openTerminal(in: first.path)
            })
        } else if single, first.type != .brokenLink {
            menu.append(MenuItem("Open in Text Editor", icon: "document-edit") { [self] in edit(first.path) })
            for application in Self.applications(for: first).prefix(6) {
                menu.append(MenuItem("Open with \(application.name)", icon: application.value("Icon") ?? "application-x-executable") {
                    [self] in open(first, with: application)
                })
            }
            if DesktopImage.isPicture(first.path) {
                menu.append(MenuItem("Set as Background", icon: "image-x-generic") { [self] in
                    setBackground(first.path)
                })
            }
        }
        menu += [
            .separator,
            MenuItem("Cut", icon: "edit-cut", shortcut: "Ctrl+X") { [self] in copy(paths, cut: true, time: time) },
            MenuItem("Copy", icon: "edit-copy", shortcut: "Ctrl+C") { [self] in copy(paths, cut: false, time: time) },
        ]
        if single, first.isDirectory {
            menu.append(MenuItem("Paste Into Folder", icon: "edit-paste", enabled: context.clipboard.hasContent) {
                [self] in paste(into: first.path, time: time)
            })
        }
        menu += [
            .separator,
            MenuItem("Rename", icon: "edit|document-edit", shortcut: "F2", enabled: single) { rename(first) },
            MenuItem("Move to Trash", icon: "user-trash", shortcut: "Del") { [self] in moveToTrash(paths) },
            .separator, properties,
        ]
        return menu
    }

    /// "Create New" and paste commands for the empty area of `directory`.
    func creationMenu(in directory: String, time: Time, created: @escaping (String) -> Void) -> [MenuItem] {
        let writable = access(directory, W_OK) == 0
        let paste = writable && context.clipboard.hasContent
        return [
            MenuItem("New Folder", icon: "folder-new|folder", enabled: writable) { [self] in
                newFolder(in: directory).map(created)
            },
            MenuItem("New Text File", icon: "document-new", enabled: writable) { [self] in
                newFile(in: directory).map(created)
            },
            .separator,
            MenuItem("Paste", icon: "edit-paste", shortcut: "Ctrl+V", enabled: paste) { [self] in
                self.paste(into: directory, time: time)
            },
            MenuItem("Paste as Link", enabled: paste) { [self] in
                self.paste(into: directory, time: time, link: true)
            },
        ]
    }
}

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
