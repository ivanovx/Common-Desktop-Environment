import CCairo
import CX11
import MotifGraphics
import MotifTheme
import MotifX11

/// One row of a cascading menu.
public final class CascadeMenuEntry {
    public enum Kind {
        case item
        case submenu([CascadeMenuEntry])
        case separator
    }

    public let label: String
    /// Key passed to `CascadeMenu.iconProvider`; nil leaves the icon column empty.
    public let iconKey: String?
    public let kind: Kind
    /// Opaque value for the owner (index into its action table).
    public let tag: Int
    /// Greyed out and not selectable when false.
    public let isEnabled: Bool
    /// Draws a check mark in the icon column (current view, sort order, ...).
    public let isChecked: Bool
    /// Keyboard shortcut shown at the right edge ("Ctrl+C"); display only.
    public let shortcut: String?

    public init(label: String, iconKey: String? = nil, kind: Kind = .item, tag: Int = 0,
                isEnabled: Bool = true, isChecked: Bool = false, shortcut: String? = nil) {
        self.label = label
        self.iconKey = iconKey
        self.kind = kind
        self.tag = tag
        self.isEnabled = isEnabled
        self.isChecked = isChecked
        self.shortcut = shortcut
    }

    public static func separator() -> CascadeMenuEntry {
        CascadeMenuEntry(label: "", kind: .separator)
    }

    var children: [CascadeMenuEntry]? {
        if case .submenu(let children) = kind { return children }
        return nil
    }

    var isSelectable: Bool {
        guard isEnabled else { return false }
        if case .separator = kind { return false }
        if case .submenu(let children) = kind { return !children.isEmpty }
        return true
    }
}

/// Look of the cascading (start) menu: a light body, a blue gradient
/// selection and, on the first level only, a vertical banner.
public struct CascadeMenuStyle: Sendable {
    public var background = RGBColor(hex: 0xFFFFFF)
    public var border = RGBColor(hex: 0x0855DD)
    public var light = RGBColor(hex: 0xFFFFFF)
    public var text = RGBColor(hex: 0x1C1E21)
    public var selectedText = RGBColor(hex: 0xFFFFFF)
    public var selectionTop = RGBColor(hex: 0x3F8CF3)
    public var selectionBottom = RGBColor(hex: 0x1F5FD0)
    public var selectionBorder = RGBColor(hex: 0x0A3DA8)
    public var separatorDark = RGBColor(hex: 0xB9BABB)
    public var bannerLeft = RGBColor(hex: 0x0046C8)
    public var bannerRight = RGBColor(hex: 0x288EFF)
    public var bannerText = RGBColor(hex: 0xFFFFFF)
    public var fontFamily = "Sans"
    public var fontSize = 12.0
    public var bannerFontSize = 14.0
    public var bannerWidth = 26
    /// Row height and icon size of the first level, then of the cascades.
    public var topRowHeight = 26
    public var topIconSize = 22
    public var rowHeight = 24
    public var iconSize = 20
    public var separatorHeight = 9

    public init() {}

    public static let standard = CascadeMenuStyle()
}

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

    private struct Level {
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
    private let style: CascadeMenuStyle
    private let entries: [CascadeMenuEntry]
    private let banner: String?
    private let screenWidth: Int
    private let screenHeight: Int
    private var levels: [Level] = []
    private var grabbed = false

    public init(blitter: XImageBlitter, root: Window, router: XEventRouter?, entries: [CascadeMenuEntry],
                banner: String? = nil, screenWidth: Int, screenHeight: Int, style: CascadeMenuStyle = .standard) {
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

    private func makeLevel(_ entries: [CascadeMenuEntry], banner: String?, anchorX: Int, anchorTop: Int?,
                           anchorBottom: Int?, alternateX: Int?, flipsUp: Bool = false) -> Level? {
        let isTop = banner != nil
        let rowHeight = isTop ? style.topRowHeight : style.rowHeight
        let iconSize = isTop ? style.topIconSize : style.iconSize
        let bannerWidth = banner == nil ? 0 : style.bannerWidth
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
        if let banner {
            height = max(height, Int(measure([banner], size: style.bannerFontSize, bold: true)) + 24)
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

    // MARK: Painting

    private func paint(_ level: Level, banner: String?, context: OpaquePointer) {
        let width = Double(level.width)
        let height = Double(level.height)
        CairoDrawing.fill(context, PixelRect(x: 0, y: 0, width: level.width, height: level.height),
                          style.background)
        if let banner {
            paintBanner(banner, width: level.banner, height: level.height, context: context)
        }
        // 1px frame with a light inner edge: the raised GTK2 menu look.
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.border)
        cairo_rectangle(context, 0.5, 0.5, width - 1, height - 1)
        cairo_stroke(context)
        CairoDrawing.setSource(context, style.light)
        cairo_move_to(context, Double(level.banner) + 1.5, height - 2)
        cairo_line_to(context, Double(level.banner) + 1.5, 1.5)
        cairo_line_to(context, width - 2, 1.5)
        cairo_stroke(context)
        for index in level.entries.indices {
            paintRow(level, index: index, context: context)
        }
    }

    private func paintBanner(_ text: String, width: Int, height: Int, context: OpaquePointer) {
        let gradient = cairo_pattern_create_linear(0, 0, Double(width), 0)
        cairo_pattern_add_color_stop_rgb(gradient, 0, style.bannerLeft.red, style.bannerLeft.green,
                                         style.bannerLeft.blue)
        cairo_pattern_add_color_stop_rgb(gradient, 1, style.bannerRight.red, style.bannerRight.green,
                                         style.bannerRight.blue)
        cairo_rectangle(context, 0, 0, Double(width), Double(height))
        cairo_set_source(context, gradient)
        cairo_fill(context)
        cairo_pattern_destroy(gradient)
        // Reads bottom to top, anchored at the bottom like the JDS banner.
        CairoDrawing.font(context, style.fontFamily, size: style.bannerFontSize, bold: true)
        cairo_save(context)
        cairo_translate(context, Double(width) / 2 + style.bannerFontSize * 0.36, Double(height) - 10)
        cairo_rotate(context, -Double.pi / 2)
        CairoDrawing.setSource(context, RGBColor(hex: 0x0F1089))
        CairoDrawing.showText(context, text, x: 1, y: 1)
        CairoDrawing.setSource(context, style.bannerText)
        CairoDrawing.showText(context, text, x: 0, y: 0)
        cairo_restore(context)
    }

    private func paintRow(_ level: Level, index: Int, context: OpaquePointer) {
        let entry = level.entries[index]
        let rect = level.rowRect(index, style: style)
        CairoDrawing.fill(context, rect, style.background)
        let x = Double(rect.x)
        let y = Double(rect.y)
        let width = Double(rect.width)
        let height = Double(rect.height)
        if case .separator = entry.kind {
            cairo_set_line_width(context, 1)
            CairoDrawing.setSource(context, style.separatorDark)
            cairo_move_to(context, x + 4, (y + height / 2).rounded(.down) + 0.5)
            cairo_line_to(context, x + width - 4, (y + height / 2).rounded(.down) + 0.5)
            cairo_stroke(context)
            CairoDrawing.setSource(context, style.light)
            cairo_move_to(context, x + 4, (y + height / 2).rounded(.down) + 1.5)
            cairo_line_to(context, x + width - 4, (y + height / 2).rounded(.down) + 1.5)
            cairo_stroke(context)
            return
        }
        let highlighted = level.selected == index && entry.isSelectable
        if highlighted {
            CairoDrawing.roundedRectangle(context, x: x + 0.5, y: y + 0.5, width: width - 1, height: height - 1,
                                          radius: 2)
            CairoDrawing.verticalGradient(context, top: y, bottom: y + height,
                                          from: style.selectionTop, to: style.selectionBottom, preserve: true)
            cairo_set_line_width(context, 1)
            CairoDrawing.setSource(context, style.selectionBorder)
            cairo_stroke(context)
        }
        let iconX = x + 5
        if entry.isChecked {
            let left = iconX + Double(level.iconSize) / 2 - 5
            let middle = y + height / 2
            CairoDrawing.setSource(context, highlighted ? style.selectedText : style.text)
            cairo_set_line_width(context, 2)
            cairo_move_to(context, left, middle)
            cairo_line_to(context, left + 4, middle + 4)
            cairo_line_to(context, left + 11, middle - 5)
            cairo_stroke(context)
        } else if let key = entry.iconKey, let icon = iconProvider(key, level.iconSize) {
            let iconY = y + (height - Double(level.iconSize)) / 2
            let iconWidth = Double(cairo_image_surface_get_width(icon))
            let iconHeight = Double(cairo_image_surface_get_height(icon))
            cairo_save(context)
            cairo_translate(context, iconX, iconY)
            if iconWidth != Double(level.iconSize) || iconHeight != Double(level.iconSize) {
                cairo_scale(context, Double(level.iconSize) / iconWidth, Double(level.iconSize) / iconHeight)
            }
            cairo_set_source_surface(context, icon, 0, 0)
            cairo_pattern_set_filter(cairo_get_source(context), CAIRO_FILTER_GOOD)
            cairo_paint_with_alpha(context, entry.isSelectable ? 1 : 0.45)
            cairo_restore(context)
        }
        CairoDrawing.font(context, style.fontFamily, size: style.fontSize)
        var color = highlighted ? style.selectedText : style.text
        if !entry.isSelectable { color = RGBColor(hex: 0x8A8C8F) }
        CairoDrawing.setSource(context, color)
        CairoDrawing.showText(context, entry.label, x: iconX + Double(level.iconSize) + 8,
                              y: (y + height / 2 + style.fontSize * 0.36).rounded())
        if let shortcut = entry.shortcut {
            if !highlighted { CairoDrawing.setSource(context, RGBColor(hex: 0x8A8C8F)) }
            let advance = CairoDrawing.extents(context, shortcut).x_advance
            CairoDrawing.showText(context, shortcut, x: (x + width - 12 - advance).rounded(),
                                  y: (y + height / 2 + style.fontSize * 0.36).rounded())
            CairoDrawing.setSource(context, color)
        }
        if entry.children != nil {
            let arrowX = x + width - 12
            let middle = y + height / 2
            cairo_move_to(context, arrowX, middle - 4)
            cairo_line_to(context, arrowX + 4, middle)
            cairo_line_to(context, arrowX, middle + 4)
            cairo_close_path(context)
            cairo_fill(context)
        }
    }
}

private extension CascadeMenuEntry {
    var isSeparatorRow: Bool {
        if case .separator = kind { return true }
        return false
    }
}
