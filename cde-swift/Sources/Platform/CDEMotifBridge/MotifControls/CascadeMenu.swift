import CCairo
import CDEGeometry
import CX11
import MotifGraphics
import MotifTheme
import MotifX11

/// A start menu: several override-redirect levels, each a retained
/// `ControlWindow`. Hover repaints and uploads only the two rows whose
/// highlight changed; opening a cascade paints one new window.
///
/// The menu grabs pointer and keyboard while open, so the owner forwards
/// ButtonPress, ButtonRelease, MotionNotify and KeyPress (root coordinates
/// are enough) and acts on the returned `Outcome`.
public final class CascadeMenu {
    public enum Outcome {
        case none
        case close
        case activate(CascadeMenuEntry)
    }

    public var iconProvider: (String, Int) -> OpaquePointer? = { _, _ in nil }

    /// Events of the menu's own windows that are not Expose; nil when the
    /// owner sees every event before the router does.
    public var inputHandler: ((inout XEvent) -> Bool)?

    struct Level {
        let entries: [CascadeMenuEntry]
        let surface: ControlWindow
        let x: Int
        let y: Int
        let width: Int
        let height: Int
        let banner: Int
        let rowHeight: Int
        let iconSize: Int
        let rowOffsets: [Int]
        var selected: Int?

        func contains(x px: Int, y py: Int) -> Bool {
            px >= x && px < x + width && py >= y && py < y + height
        }

        func rowRect(_ index: Int, style: CascadeMenuStyle) -> PixelRect {
            let height = entries[index].isSeparatorRow ? style.separatorHeight : rowHeight
            return PixelRect(x: banner + 2, y: rowOffsets[index], width: width - banner - 4, height: height)
        }

        func index(atLocalY localY: Int, style: CascadeMenuStyle) -> Int? {
            entries.indices.first { index in
                let rect = rowRect(index, style: style)
                return localY >= rect.y && localY < rect.maxY
            }
        }
    }

    private let blitter: XImageBlitter
    private let root: Window
    private weak var router: XEventRouter?
    let style: CascadeMenuStyle
    let entries: [CascadeMenuEntry]
    let banner: CascadeMenuBanner?
    private let screenWidth: Int
    private let screenHeight: Int
    private var levels: [Level] = []
    private var grabbed = false

    public init(blitter: XImageBlitter, root: Window, router: XEventRouter?, entries: [CascadeMenuEntry],
                banner: CascadeMenuBanner? = nil, screenWidth: Int, screenHeight: Int, style: CascadeMenuStyle = .standard) {
        self.blitter = blitter
        self.root = root
        self.router = router
        self.entries = entries
        self.banner = banner
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.style = style
    }

    deinit { close() }

    public var isOpen: Bool { !levels.isEmpty }

    /// How many levels are open.
    public var depth: Int { levels.count }
    /// The selected item of the deepest level has a submenu.
    public var selectionHasCascade: Bool {
        guard let level = levels.last, let row = level.selected else { return false }
        return level.entries[row].isSelectable && level.entries[row].children != nil
    }

    public func owns(_ window: Window) -> Bool {
        levels.contains { $0.surface.window == window }
    }

    /// Open the first level with its bottom-left corner at (`x`, `bottom`).
    @discardableResult
    public func open(x: Int, bottom: Int, time: Time = 0) -> Bool {
        close()
        return present(makeLevel(entries, banner: banner, anchorX: x, anchorTop: nil, anchorBottom: bottom,
                                 alternateX: nil), time: time)
    }

    /// Open as a context or pull-down menu with its top-left corner at
    /// (`x`, `top`). Near the right or bottom edge it opens to the other
    /// side of that point, so the pointer never starts on an item.
    @discardableResult
    public func open(x: Int, top: Int, time: Time = 0) -> Bool {
        close()
        return present(makeLevel(entries, banner: banner, anchorX: x, anchorTop: top, anchorBottom: nil,
                                 alternateX: x, flipsUp: true), time: time)
    }

    private func present(_ level: Level?, time: Time) -> Bool {
        guard let level else { return false }
        levels = [level]
        let display = blitter.display
        let window = level.surface.window
        let mask = UInt32(XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.pointerMotion)
        // owner_events: rows of every level get their own coordinates;
        // anything outside the menu is reported to the first level.
        grabbed = XGrabPointer(display, window, 1, mask, 1, 1, 0, 0, time) == 0
        _ = XGrabKeyboard(display, window, 0, 1, 1, time)
        return grabbed
    }

    public func close() {
        guard !levels.isEmpty else { return }
        let display = blitter.display
        if grabbed {
            XUngrabPointer(display, 0)
            grabbed = false
        }
        XUngrabKeyboard(display, 0)
        for level in levels.reversed() { level.surface.destroy() }
        levels.removeAll()
    }

    /// Icons arrived (e.g. decoded off the main thread): repaint open levels.
    public func refreshIcons() {
        for level in levels { level.surface.redraw() }
    }

    // MARK: Input

    public func pointerMoved(rootX: Int, rootY: Int) {
        guard let (levelIndex, row) = hit(rootX: rootX, rootY: rootY) else { return }
        guard let row else { return }
        // Pointer back on a parent: close the cascades below the hovered one.
        if levels[levelIndex].selected == row {
            if levels.count > levelIndex + 1, levels[levelIndex].entries[row].children == nil {
                truncate(to: levelIndex + 1)
            }
            return
        }
        truncate(to: levelIndex + 1)
        select(row, in: levelIndex)
        if levels[levelIndex].entries[row].isSelectable, levels[levelIndex].entries[row].children != nil {
            openCascade(from: levelIndex, row: row)
        }
    }

    public func buttonPressed(rootX: Int, rootY: Int) -> Outcome {
        guard let (levelIndex, row) = hit(rootX: rootX, rootY: rootY) else { return .close }
        if let row, levels[levelIndex].entries[row].children != nil, levels.count == levelIndex + 1 {
            select(row, in: levelIndex)
            openCascade(from: levelIndex, row: row)
        }
        return .none
    }

    public func buttonReleased(rootX: Int, rootY: Int) -> Outcome {
        guard let (levelIndex, row) = hit(rootX: rootX, rootY: rootY), let row else { return .none }
        let entry = levels[levelIndex].entries[row]
        guard entry.isSelectable, entry.children == nil else { return .none }
        return .activate(entry)
    }

    public enum Key {
        case up, down, left, right, activate, escape
    }

    public func key(_ key: Key) -> Outcome {
        guard let deepest = levels.indices.last else { return .close }
        switch key {
        case .escape:
            return .close
        case .up, .down:
            let level = levels[deepest]
            let selectable = level.entries.indices.filter { level.entries[$0].isSelectable }
            guard !selectable.isEmpty else { return .none }
            let next: Int
            if let current = level.selected, let position = selectable.firstIndex(of: current) {
                next = selectable[(position + (key == .up ? selectable.count - 1 : 1)) % selectable.count]
            } else {
                next = key == .up ? selectable.last! : selectable.first!
            }
            select(next, in: deepest)
        case .left:
            if deepest > 0 { truncate(to: deepest) }
        case .right, .activate:
            guard let row = levels[deepest].selected else { return .none }
            let entry = levels[deepest].entries[row]
            if entry.children != nil {
                openCascade(from: deepest, row: row)
                if levels.count > deepest + 1 {
                    let child = levels[deepest + 1]
                    if let first = child.entries.indices.first(where: { child.entries[$0].isSelectable }) {
                        select(first, in: deepest + 1)
                    }
                }
            } else if key == .activate, entry.isSelectable {
                return .activate(entry)
            }
        }
        return .none
    }

    // MARK: Levels

    private func hit(rootX: Int, rootY: Int) -> (Int, Int?)? {
        for index in levels.indices.reversed() where levels[index].contains(x: rootX, y: rootY) {
            let level = levels[index]
            return (index, level.index(atLocalY: rootY - level.y, style: style))
        }
        return nil
    }

    private func truncate(to count: Int) {
        while levels.count > count {
            levels.removeLast().surface.destroy()
        }
        // The new deepest level keeps its highlight only on an open cascade.
        if let last = levels.indices.last, levels.count == count,
           let selected = levels[last].selected, levels[last].entries[selected].children != nil {
            select(nil, in: last)
        }
    }

    private func select(_ row: Int?, in levelIndex: Int) {
        let previous = levels[levelIndex].selected
        guard previous != row else { return }
        levels[levelIndex].selected = row
        let level = levels[levelIndex]
        if let previous { level.surface.invalidate(level.rowRect(previous, style: style)) }
        if let row { level.surface.invalidate(level.rowRect(row, style: style)) }
        level.surface.commit()
    }

    private func openCascade(from levelIndex: Int, row: Int) {
        guard let children = levels[levelIndex].entries[row].children, !children.isEmpty else { return }
        truncate(to: levelIndex + 1)
        // truncate() may have dropped the parent highlight; restore it.
        if levels[levelIndex].selected != row { select(row, in: levelIndex) }
        let parent = levels[levelIndex]
        let rect = parent.rowRect(row, style: style)
        guard let level = makeLevel(children, banner: nil, anchorX: parent.x + parent.width - 3,
                                    anchorTop: parent.y + rect.y - 3, anchorBottom: nil,
                                    alternateX: parent.x + 3) else { return }
        levels.append(level)
    }

    private func makeLevel(_ entries: [CascadeMenuEntry], banner: CascadeMenuBanner?, anchorX: Int, anchorTop: Int?,
                           anchorBottom: Int?, alternateX: Int?, flipsUp: Bool = false) -> Level? {
        let isTop = banner != nil
        let rowHeight = isTop ? style.topRowHeight : style.rowHeight
        let iconSize = isTop ? style.topIconSize : style.iconSize
        let bannerWidth = banner.map { $0.logo == nil ? style.bannerWidth : style.logoBannerWidth } ?? 0
        var offsets: [Int] = []
        var y = 3
        for entry in entries {
            offsets.append(y)
            y += entry.isSeparatorRow ? style.separatorHeight : rowHeight
        }
        let contentHeight = y + 3
        let textWidth = measure(entries.map(\.label))
        let hasCascade = entries.contains { $0.children != nil }
        let shortcuts = entries.compactMap(\.shortcut)
        let shortcutWidth = shortcuts.isEmpty ? 0 : Int(measure(shortcuts).rounded(.up)) + 24
        let width = max(150, bannerWidth + 8 + iconSize + 10 + Int(textWidth.rounded(.up)) + shortcutWidth
            + (hasCascade ? 30 : 18))
        var height = contentHeight
        if let banner, banner.logo == nil {
            height = max(height, Int(measure([banner.text], size: style.bannerFontSize, bold: true)) + 24)
        }
        // Keep the level on screen: flip a cascade to the left of its
        // parent, slide it up when it would run off the bottom.
        var x = anchorX
        if x + width > screenWidth {
            x = alternateX.map { $0 - width } ?? (screenWidth - width)
        }
        x = max(0, x)
        var top = anchorTop ?? ((anchorBottom ?? height) - height)
        if top + height > screenHeight {
            top = flipsUp && top >= height ? top - height : screenHeight - height
        }
        top = max(0, top)

        let surface = ControlWindow(
            blitter: blitter, parent: root, x: x, y: top, width: width, height: height,
            eventMask: XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.pointerMotion
                | XEventMask.keyPress,
            router: router
        )
        guard surface.isAlive else { return nil }
        let level = Level(entries: entries, surface: surface, x: x, y: top, width: width, height: height,
                          banner: bannerWidth, rowHeight: rowHeight, iconSize: iconSize,
                          rowOffsets: offsets, selected: nil)
        surface.inputHandler = inputHandler
        surface.paint = { [unowned self, unowned surface] context in
            // Read the live level so repaints see the current highlight;
            // the first paint happens before the level is appended.
            let current = levels.first { $0.surface === surface } ?? level
            paint(current, banner: banner, context: context)
        }
        surface.show()
        surface.commit()
        return level
    }

    private func measure(_ labels: [String], size: Double? = nil, bold: Bool = false) -> Double {
        guard let image = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1) else { return 120 }
        defer { cairo_surface_destroy(image) }
        guard let context = cairo_create(image) else { return 120 }
        defer { cairo_destroy(context) }
        CairoDrawing.font(context, style.fontFamily, size: size ?? style.fontSize, bold: bold)
        return labels.map { CairoDrawing.extents(context, $0).x_advance }.max() ?? 0
    }

}
