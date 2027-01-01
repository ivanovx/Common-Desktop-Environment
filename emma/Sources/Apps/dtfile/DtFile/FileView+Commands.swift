import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

extension FileView {
    // MARK: - Действия

    func perform(_ id: String, time: Time = 0) {
        switch id {
        case "back": goBack()
        case "forward": goForward()
        case "up": goUp()
        case "home": navigate(to: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
        case "hidden": filter.showHidden.toggle(); reload(keepScroll: true)
        case "view": view = view.next; clampScroll()
        case "view-icon": view = .largeIcon; clampScroll()
        case "view-brief": view = .smallIcon; clampScroll()
        case "view-detailed": view = .attributes; clampScroll()
        case "view-custom": view = .noIcon; clampScroll()
        case "order": sort.order = sort.order.next; reload(keepScroll: true)
        case "dir": sort.direction = sort.direction == .ascending ? .descending : .ascending; reload(keepScroll: true)
        case "sort-name": sort.order = .alphabetical; reload(keepScroll: true)
        case "sort-type": sort.order = .fileType; reload(keepScroll: true)
        case "sort-date": sort.order = .date; reload(keepScroll: true)
        case "sort-size": sort.order = .size; reload(keepScroll: true)
        case "trash": navigate(to: trash.directory)
        case "mkdir": actions.newFolder(in: currentPath).map(startRename)
        case "mkfile": actions.newFile(in: currentPath).map(startRename)
        case "reread": reload(keepScroll: true)
        case "delete": if inTrash { actions.deleteForever(selectedPaths) } else { actions.moveToTrash(selectedPaths) }
        case "restore": actions.restore(selectedPaths)
        case "empty": actions.emptyTrash()
        case "open": selectedEntries.prefix(16).forEach(open)
        case "rename": if let entry = selectedEntries.first { startRename(entry.path) }
        case "properties": actions.showProperties(selectedPaths.isEmpty ? [currentPath] : selectedPaths)
        case "terminal": actions.openTerminal(in: currentPath)
        case "background": actions.chooseBackground()
        case "copy": actions.copy(selectedPaths, cut: false, time: time)
        case "cut": actions.copy(selectedPaths, cut: true, time: time)
        case "paste": actions.paste(into: currentPath, time: time)
        case "select-all": selected = Set(entries.filter { $0.name != ".." }.map(\.name))
        case "quit": close()
        case "about": status = "dtfile - EDS file manager"
        default: break
        }
        needsRedraw = true
    }

    var selectedPaths: [String] { selectedEntries.map(\.path) }

    func startRename(_ path: String) {
        guard let index = entries.firstIndex(where: { $0.path == path && $0.name != ".." }) else { return }
        selected = [entries[index].name]
        anchor = index
        reveal(entries[index].name)
        rename = (entries[index].name, TextEditor(fileName: entries[index].name, isDirectory: entries[index].isDirectory))
        needsRedraw = true
    }

    func commitRename() {
        guard let current = rename else { return }
        rename = nil
        needsRedraw = true
        let name = current.editor.text
        guard !name.isEmpty, name != current.name else { return }
        _ = actions.rename((currentPath as NSString).appendingPathComponent(current.name), to: name)
    }

    /// Превърта така, че елементът да се вижда.
    func reveal(_ name: String) {
        guard let index = entries.firstIndex(where: { $0.name == name }) else { return }
        let rect = itemRect(index)
        if rect.y < contentRect.y { scroll -= contentRect.y - rect.y }
        if rect.maxY > contentRect.maxY { scroll += rect.maxY - contentRect.maxY }
        clampScroll()
        needsRedraw = true
    }
}
