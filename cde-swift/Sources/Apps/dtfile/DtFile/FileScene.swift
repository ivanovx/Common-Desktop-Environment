import DtFileCore
import Foundation
import MotifControls
import MotifGraphics

/// How one part of the file window looks: everything that its painting
/// depends on. See `PaintedScene`.
enum FileLook: Hashable {
    case background
    case item(ItemLook)
    case band
    case renameField(TextEditor)
    case tree
    case treeRow(label: String, depth: Int, current: Bool, expanded: Bool)
    case treeEdge
    case scrollTrack
    case scrollThumb
    case menuBar
    case menuButton(label: String, open: Bool)
    case toolbar
    case toolButton(id: String, label: String, active: Bool)
    case pathBar
    case location(String)
    case locationField(TextEditor)
    case statusBar
    case statusText(String)
    case showAll(Bool)
}

/// An entry in the file pane.
struct ItemLook: Hashable {
    var name: String
    var view: ViewMode
    var icon: String
    /// The icon arrives later, from a worker thread.
    var hasIcon: Bool
    var isLink: Bool
    var isSelected: Bool
    /// Cut to the clipboard.
    var isFaded: Bool
    var isDropTarget: Bool
    /// The name is under the field in which it is edited.
    var isRenamed: Bool
    /// Only for the view that shows more than the name.
    var details: FileEntry?
}

typealias FilePart = ScenePart<FileLook>

extension FileView {
    /// The whole window as it should look now, from the back to the front.
    /// Records where the buttons, the tree rows and the fields are.
    func fileParts() -> [FilePart] {
        var parts = [FilePart(Rect(x: 0, y: 0, width: width, height: height), .background)]
        addItems(to: &parts)
        addTree(to: &parts)
        addScrollbar(to: &parts)
        addMenuBar(to: &parts)
        addToolbar(to: &parts)
        addPathBar(to: &parts)
        addStatus(to: &parts)
        return parts
    }

    // The file pane is kept white while the surrounding controls use classic gray chrome.
    private func addItems(to parts: inout [FilePart]) {
        let pane = filePaneRect
        func add(_ frame: Rect, _ look: FileLook) { parts.append(FilePart(frame, look, visible: frame.intersection(pane))) }
        for index in items(in: pane) { add(itemRect(index), .item(itemLook(entries[index]))) }
        if case .band(let x, let y, _) = press { add(bandRect(x, y), .band) }
        if let rename, let rect = renameRect(rename.name, rename.editor) { add(rect, .renameField(rename.editor)) }
    }

    private func itemLook(_ entry: FileEntry) -> ItemLook {
        let icon = entry.name == ".." ? "go-up|folder" : FileIcon.key(for: entry, home: actions.home)
        return ItemLook(name: entry.name, view: view, icon: icon,
                        hasIcon: view != .noIcon && context.icon(icon, size: view.iconSize) != nil,
                        isLink: entry.isSymlink, isSelected: selected.contains(entry.name),
                        isFaded: entry.name != ".." && context.clipboard.isCut(entry.path),
                        isDropTarget: dropHighlight == entry.name, isRenamed: rename?.name == entry.name,
                        details: view == .attributes ? entry : nil)
    }

    private func addTree(to parts: inout [FilePart]) {
        let pane = Rect(x: 0, y: contentRect.y, width: treeWidth, height: contentRect.height)
        parts.append(FilePart(pane, .tree))
        treeButtons = []
        let components = IconicPath.components(of: currentPath, restrictedRoot: restrictedRoot)
        let count = components.count + (treeExpanded ? folders.count : 0)
        treeScroll = max(0, min(treeScroll, max(0, count * treeRowH - pane.height)))
        for index in treeScroll / treeRowH..<min(count, (treeScroll + pane.height + treeRowH - 1) / treeRowH) {
            let row: TreeRow
            if index < components.count {
                let isLast = index == components.count - 1
                row = TreeRow(path: components[index].path, label: components[index].label, depth: index,
                              current: isLast, expanded: !isLast || treeExpanded)
            } else {
                let folder = folders[index - components.count]
                row = TreeRow(path: folder.path, label: folder.name, depth: components.count, current: false, expanded: false)
            }
            let rect = Rect(x: 0, y: pane.y + index * treeRowH - treeScroll, width: pane.width, height: treeRowH)
            parts.append(FilePart(rect, .treeRow(label: row.label, depth: row.depth, current: row.current, expanded: row.expanded),
                                  visible: rect.intersection(pane)))
            treeButtons.append((rect, row.path, treeTwisty(rect, depth: row.depth), row.current))
        }
        parts.append(FilePart(Rect(x: pane.maxX, y: pane.y, width: 2, height: pane.height), .treeEdge))
    }

    func treeTwisty(_ row: Rect, depth: Int) -> Rect { Rect(x: 3 + depth * 12, y: row.y + 4, width: 12, height: 12) }

    private func addScrollbar(to parts: inout [FilePart]) {
        let total = contentHeight, vis = contentRect.height
        guard total > vis else { return }
        let track = Rect(x: width - 10, y: contentRect.y, width: 10, height: vis)
        let thumb = max(16, vis * vis / total)
        parts.append(FilePart(track, .scrollTrack))
        let rect = Rect(x: track.x, y: track.y + (vis - thumb) * scroll / max(1, total - vis), width: 10, height: thumb)
        parts.append(FilePart(rect, .scrollThumb, visible: rect.intersection(track)))
    }

    private func addMenuBar(to parts: inout [FilePart]) {
        parts.append(FilePart(Rect(x: 0, y: 0, width: width, height: menuH), .menuBar))
        menuButtons = []
        var x = 4
        for (id, label) in [("file", "File"), ("edit", "Edit"), ("layout", "Layout"),
                            ("commands", "Commands"), ("help", "Help")] {
            let rect = Rect(x: x, y: 1, width: canvas.textWidth(label) + 18, height: menuH - 2)
            parts.append(FilePart(rect, .menuButton(label: label, open: activeMenu == id)))
            menuButtons.append(Button(id: id, label: label, rect: rect))
            x = rect.maxX + 2
        }
    }

    private func addToolbar(to parts: inout [FilePart]) {
        parts.append(FilePart(Rect(x: 0, y: menuH, width: width, height: toolbarH), .toolbar))
        let items = [("back", "Back"), ("up", "Up"), ("forward", "Forward"),
                     ("reread", "Rescan"), ("home", "Home"), ("view-icon", "Icon"),
                     ("view-brief", "Brief"), ("view-detailed", "Detailed"), ("view-custom", "Custom")]
        buttons = []
        var x = 3
        for (id, label) in items where x < width {
            let rect = Rect(x: x, y: menuH + 2, width: min(58, width - x), height: toolbarH - 4)
            let isSelectedView = (id == "view-icon" && view == .largeIcon)
                || (id == "view-brief" && view == .smallIcon)
                || (id == "view-detailed" && view == .attributes)
                || (id == "view-custom" && view == .noIcon)
            parts.append(FilePart(rect, .toolButton(id: id, label: label, active: isSelectedView)))
            buttons.append(Button(id: id, label: label, rect: rect))
            x += rect.width + 2
        }
    }

    private func addPathBar(to parts: inout [FilePart]) {
        let bar = Rect(x: 0, y: menuH + toolbarH, width: width, height: pathH)
        parts.append(FilePart(bar, .pathBar))
        locationRect = Rect(x: 70, y: bar.y + 3, width: max(1, width - 76), height: pathH - 6)
        parts.append(FilePart(locationRect, locationEditing ? .locationField(location) : .location(currentPath)))
    }

    private func addStatus(to parts: inout [FilePart]) {
        let bar = Rect(x: 0, y: height - statusH, width: width, height: statusH)
        parts.append(FilePart(bar, .statusBar))
        let boxWidth = canvas.textWidth(Self.showAllLabel) + 28
        showAllRect = Rect(x: max(0, width - boxWidth - 8), y: bar.y + 2, width: boxWidth, height: statusH - 4)
        parts.append(FilePart(showAllRect, .showAll(filter.showHidden)))
        let base = "\(shownCount) items" + (selected.isEmpty ? "" : ", \(selected.count) selected")
        parts.append(FilePart(Rect(x: 0, y: bar.y + 1, width: showAllRect.x, height: statusH - 1),
                              .statusText(status.isEmpty ? base : status)))
    }

    static let showAllLabel = "Show all files"
}

extension ViewMode {
    var iconSize: Int { self == .largeIcon ? 48 : 16 }
}
