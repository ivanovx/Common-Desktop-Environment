import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

extension FileView {
    // MARK: - Данни

    func reload(keepScroll: Bool = false, silent: Bool = false) {
        do {
            let new = try DirectoryListing.read(currentPath, filter: filter, sort: sort, restrictedRoot: restrictedRoot)
            if new != entries { entries = new; needsRedraw = true }
            if !selected.isEmpty { selected.formIntersection(entries.map(\.name)) }
            if !keepScroll { scroll = 0 }
            if !silent { status = "" }
        } catch {
            status = "\(error)"
            needsRedraw = true
        }
        if let current = rename, !entries.contains(where: { $0.name == current.name }) { rename = nil }
        // Всяка смяна на заглавието буди window manager-а.
        if shownTitle != windowTitle {
            shownTitle = windowTitle
            context.setTitle(surface.window, windowTitle)
        }
        watcher?.watch([currentPath])
        pollIfNeeded()
        clampScroll()
    }

    func navigate(to path: String, recordHistory: Bool = true) {
        let expandedPath = path.hasPrefix("~/")
            ? ((ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) as NSString).appendingPathComponent(String(path.dropFirst(2)))
            : path
        var isDir: ObjCBool = false
        let p = (expandedPath as NSString).standardizingPath
        guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue else {
            status = "\(p): not a directory"; needsRedraw = true; return
        }
        if let r = restrictedRoot, !(p == r || p.hasPrefix(r + "/")) {
            status = "Access outside \(r) is restricted"; needsRedraw = true; return
        }
        guard access(p, R_OK) == 0 else { status = "\(p): permission denied"; needsRedraw = true; return }
        if p != currentPath, recordHistory {
            backHistory.append(currentPath)
            forwardHistory = []
        }
        currentPath = p
        locationEditing = false
        rename = nil
        treeScroll = 0
        selected = []; anchor = nil
        reload()
    }

    func goUp() {
        if let p = IconicPath.parent(of: currentPath, restrictedRoot: restrictedRoot) { navigate(to: p) }
    }

    func goBack() {
        guard let path = backHistory.last else { return }
        let previous = currentPath
        navigate(to: path, recordHistory: false)
        if currentPath != previous {
            backHistory.removeLast()
            forwardHistory.append(previous)
        }
    }

    func goForward() {
        guard let path = forwardHistory.last else { return }
        let previous = currentPath
        navigate(to: path, recordHistory: false)
        if currentPath != previous {
            forwardHistory.removeLast()
            backHistory.append(previous)
        }
    }

    func open(_ e: FileEntry) {
        if e.isDirectory { navigate(to: e.name == ".." ? (currentPath as NSString).deletingLastPathComponent
                                    .isEmpty ? "/" : (currentPath as NSString).deletingLastPathComponent : e.path) ; return }
        actions.open(e)
        needsRedraw = true
    }

    var selectedEntries: [FileEntry] { entries.filter { selected.contains($0.name) && $0.name != ".." } }
    var inTrash: Bool { currentPath == trash.directory || currentPath.hasPrefix(trash.directory + "/") }
}
