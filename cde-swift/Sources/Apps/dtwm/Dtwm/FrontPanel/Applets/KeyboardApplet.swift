import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

/// The X keyboard as the applet needs it (XKB, in the window manager).
struct KeyboardBackend {
    /// The active group: the index of the layout in use.
    let group: () -> Int
    let lockGroup: (Int) -> Void
    /// The layouts and options the server has now.
    let setup: () -> KeyboardSetup
}

/// The language of the keyboard: shows the layout in use, switches on a
/// click, and lets the user add and remove languages and pick the keys
/// that switch between them.
final class KeyboardApplet: PanelApplet {
    let id = "keyboard"
    let title = "Keyboard"
    let isAvailable = true

    private let host: AppletHost
    private let backend: KeyboardBackend
    private lazy var catalog = KeyboardLayoutCatalog()
    private var setup = KeyboardSetup(layouts: [], options: [])
    private var group = 0

    init(host: AppletHost, backend: KeyboardBackend) {
        self.host = host
        self.backend = backend
        setup = backend.setup()
        // The languages chosen here come back at the next login.
        if let saved = host.settings.list("keyboard.layouts")?.compactMap(KeyboardLayout.init(code:)), !saved.isEmpty,
           saved != setup.layouts || switchKey != setup.switchKey {
            apply(saved)
        }
        _ = refresh()
    }

    private var current: KeyboardLayout? {
        setup.layouts.indices.contains(group) ? setup.layouts[group] : setup.layouts.first
    }

    /// The saved choice; the server's when nothing is saved.
    private var switchKey: LayoutSwitchKey? {
        guard let saved = host.settings.string("keyboard.switch") else { return setup.switchKey }
        return LayoutSwitchKey(rawValue: saved)
    }

    func refresh() -> Bool {
        let newGroup = backend.group()
        defer { group = newGroup }
        return newGroup != group
    }

    /// The server's keyboard changed (setxkbmap, another program).
    func reloadSetup() {
        setup = backend.setup()
        group = backend.group()
        host.changed()
    }

    private var label: String { current?.shortLabel ?? "??" }

    func width(_ context: OpaquePointer) -> Int {
        max(34, Int(PanelControls.appletTextWidth(context, label, bold: true, size: 12).rounded(.up)) + 16)
    }

    func draw(_ context: OpaquePointer, _ rect: PixelRect) {
        PanelControls.appletCell(context, rect)
        let width = Double(rect.width)
        // Measured in the same font the text is drawn with.
        let textWidth = PanelControls.appletTextWidth(context, label, bold: true, size: 12)
        PanelControls.appletText(context, label, x: Double(rect.x) + (width - textWidth) / 2, rect: rect,
                                 bold: true, size: 12)
    }

    func activate() {
        guard setup.layouts.count > 1 else { return }
        select((group + 1) % setup.layouts.count)
    }

    func scroll(up: Bool) -> Bool {
        guard setup.layouts.count > 1 else { return false }
        select((group + (up ? setup.layouts.count - 1 : 1)) % setup.layouts.count)
        return true
    }

    private func select(_ index: Int) {
        backend.lockGroup(index)
        group = index
        host.changed()
    }

    // MARK: changing the layouts

    private func apply(_ layouts: [KeyboardLayout], switchKey key: LayoutSwitchKey?? = nil) {
        let key = key ?? switchKey
        host.settings.set("keyboard.layouts", list: layouts.map(\.code))
        host.settings.set("keyboard.switch", key?.rawValue ?? "none")
        var wanted = setup
        wanted.layouts = layouts
        let argv = wanted.setxkbmapArguments(switchKey: key)
        guard CommandFinder.find("setxkbmap") != nil else {
            host.report("setxkbmap is not installed: the keyboard languages cannot be changed")
            return
        }
        host.execute(argv) { [weak self] _ in self?.reloadSetup() }
    }

    private func add(_ layout: KeyboardLayout) {
        guard !setup.layouts.contains(layout) else { return }
        // XKB has four groups.
        guard setup.layouts.count < 4 else {
            host.report("the keyboard can have at most four languages")
            return
        }
        apply(setup.layouts + [layout])
    }

    private func remove(_ layout: KeyboardLayout) {
        let rest = setup.layouts.filter { $0 != layout }
        guard !rest.isEmpty else { return }
        apply(rest)
    }

    private func move(_ layout: KeyboardLayout, by offset: Int) {
        guard let index = setup.layouts.firstIndex(of: layout) else { return }
        let target = index + offset
        guard setup.layouts.indices.contains(target) else { return }
        var layouts = setup.layouts
        layouts.swapAt(index, target)
        apply(layouts)
    }

    // MARK: menu

    func menu() -> [AppletMenuItem] {
        var items = setup.layouts.enumerated().map { index, layout in
            AppletMenuItem(catalog.name(of: layout), checked: index == group) { [unowned self] in select(index) }
        }
        items.append(.separator)
        items.append(AppletMenuItem("Add language", children: addMenu()))
        items.append(AppletMenuItem("Remove language", children: setup.layouts.map { layout in
            AppletMenuItem(catalog.name(of: layout), enabled: setup.layouts.count > 1) { [unowned self] in
                remove(layout)
            }
        }))
        if setup.layouts.count > 1 {
            items.append(AppletMenuItem("Order", children: setup.layouts.enumerated().map { index, layout in
                AppletMenuItem(catalog.name(of: layout), children: [
                    AppletMenuItem("Move up", enabled: index > 0) { [unowned self] in move(layout, by: -1) },
                    AppletMenuItem("Move down", enabled: index < setup.layouts.count - 1) { [unowned self] in
                        move(layout, by: 1)
                    },
                ])
            }))
        }
        let key = switchKey
        var keys = LayoutSwitchKey.allCases.map { option in
            AppletMenuItem(option.label, checked: option == key) { [unowned self] in
                apply(setup.layouts, switchKey: .some(option))
            }
        }
        keys.append(AppletMenuItem("None", checked: key == nil) { [unowned self] in
            apply(setup.layouts, switchKey: .some(nil))
        })
        items.append(AppletMenuItem("Switch languages with", children: keys))
        return items
    }

    /// The layouts XKB knows, grouped by their first letter so no menu is
    /// taller than the screen; layouts with variants open a submenu.
    private func addMenu() -> [AppletMenuItem] {
        let entries = catalog.entries
        guard !entries.isEmpty else { return [.info("No keyboard layouts found (xkb-data)")] }
        func item(_ entry: KeyboardLayoutCatalog.Entry) -> AppletMenuItem {
            let base = KeyboardLayout(entry.layout)
            let chosen = setup.layouts
            guard !entry.variants.isEmpty else {
                return AppletMenuItem(entry.name, checked: chosen.contains(base), enabled: !chosen.contains(base)) {
                    [unowned self] in add(base)
                }
            }
            var children = [AppletMenuItem(entry.name, checked: chosen.contains(base), enabled: !chosen.contains(base)) {
                [unowned self] in add(base)
            }]
            children += entry.variants.map { variant, name in
                let layout = KeyboardLayout(entry.layout, variant: variant)
                return AppletMenuItem(name, checked: chosen.contains(layout), enabled: !chosen.contains(layout)) {
                    [unowned self] in add(layout)
                }
            }
            return AppletMenuItem(entry.name, children: children)
        }
        var groups: [(String, [KeyboardLayoutCatalog.Entry])] = []
        for entry in entries {
            let letter = String(entry.name.prefix(1)).uppercased()
            if groups.last?.0 == letter { groups[groups.count - 1].1.append(entry) } else { groups.append((letter, [entry])) }
        }
        // Join small letters into ranges of about 20 layouts.
        var menu: [AppletMenuItem] = []
        var pending: [(String, [KeyboardLayoutCatalog.Entry])] = []
        func flush() {
            guard let first = pending.first, let last = pending.last else { return }
            let label = first.0 == last.0 ? first.0 : "\(first.0) – \(last.0)"
            menu.append(AppletMenuItem(label, children: pending.flatMap(\.1).map(item)))
            pending.removeAll()
        }
        for group in groups {
            if !pending.isEmpty, pending.reduce(0, { $0 + $1.1.count }) + group.1.count > 20 { flush() }
            pending.append(group)
        }
        flush()
        return menu
    }
}
