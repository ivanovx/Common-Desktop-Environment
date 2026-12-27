import CCairo
import CDEGeometry
import CX11
import DtwmCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

/// Window menu (f.menu / f.post_wmenu) drawn with the shared menu control.
///
/// Hovering repaints and uploads only the previously and newly highlighted
/// rows; Expose re-uploads the retained image.
final class PopupMenu {
    private let menu: MwmMenu
    private let rows: [Controls.MenuRow]
    private let itemHeight = 24
    private let width = 240
    private let display: OpaquePointer
    private var surface: ControlWindow?
    private var selectedIndex: Int?
    private var keyboardGrabbed = false

    init(blitter: XImageBlitter, root: Window, router: XEventRouter, menu: MwmMenu) {
        self.menu = menu
        display = blitter.display
        rows = menu.items.map { item in
            if case .separator = item.action { return Controls.MenuRow(label: "", isSeparator: true) }
            return Controls.MenuRow(label: item.label, mnemonic: item.mnemonic,
                                    shortcut: item.accelerator.map(PopupMenu.displayShortcut))
        }
        let created = ControlWindow(
            blitter: blitter, parent: root, width: width, height: menu.items.count * itemHeight + 4,
            eventMask: XEventMask.keyPress | XEventMask.buttonPress | XEventMask.pointerMotion,
            router: router
        )
        guard created.isAlive else { return }
        created.paint = { [unowned self] context in paint(context) }
        surface = created
    }

    var window: Window { surface?.window ?? 0 }

    func show(at x: Int, y: Int) -> Bool {
        guard let surface else { return false }
        surface.move(x: x, y: y)
        surface.show()
        keyboardGrabbed = XGrabKeyboard(display, surface.window, 0, 1, 1, 0) == 0
        surface.commit()
        return keyboardGrabbed
    }

    private func rowRect(_ index: Int) -> PixelRect {
        PixelRect(x: 0, y: 2 + index * itemHeight, width: width, height: itemHeight)
    }

    private func paint(_ context: OpaquePointer) {
        Controls.popupBackground(context, width: width, height: menu.items.count * itemHeight + 4)
        for index in rows.indices {
            Controls.menuRow(context, rows[index], rect: rowRect(index), highlighted: index == selectedIndex)
        }
    }

    func render() { surface?.redraw() }

    /// Pointer motion: move the highlight to `index`. Only the two affected
    /// rows are repainted; motion outside any row keeps the highlight.
    func highlight(_ index: Int?) {
        guard let index, index != selectedIndex else { return }
        select(index)
    }

    private func select(_ index: Int?) {
        let previous = selectedIndex
        selectedIndex = index
        if let previous { surface?.invalidate(rowRect(previous)) }
        if let index { surface?.invalidate(rowRect(index)) }
        surface?.commit()
    }

    func item(at y: Int) -> MwmMenuItem? {
        itemIndex(at: y).map { menu.items[$0] }
    }

    func itemIndex(at y: Int) -> Int? {
        guard y >= 2 else { return nil }
        let index = (y - 2) / itemHeight
        return menu.items.indices.contains(index) ? index : nil
    }

    func selectNext(backward: Bool) {
        let selectable = menu.items.indices.filter { isSelectable(menu.items[$0]) }
        guard !selectable.isEmpty else { return }
        let next: Int?
        if let selectedIndex, let current = selectable.firstIndex(of: selectedIndex) {
            next = selectable[(current + (backward ? selectable.count - 1 : 1)) % selectable.count]
        } else {
            next = backward ? selectable.last : selectable.first
        }
        select(next)
    }

    func selectedItem() -> MwmMenuItem? {
        guard let selectedIndex, menu.items.indices.contains(selectedIndex),
              isSelectable(menu.items[selectedIndex]) else { return nil }
        return menu.items[selectedIndex]
    }

    func item(mnemonic: String) -> MwmMenuItem? {
        menu.items.first {
            isSelectable($0) && $0.mnemonic?.caseInsensitiveCompare(mnemonic) == .orderedSame
        }
    }

    func item(acceleratorKey: String, modifiers: UInt32) -> MwmMenuItem? {
        menu.items.first { item in
            guard isSelectable(item), let accelerator = item.accelerator,
                  let chord = MwmConfiguration.parseKeyChord(accelerator) else { return false }
            return chord.name.caseInsensitiveCompare(acceleratorKey) == .orderedSame
                && chord.modifiers == modifiers
        }
    }

    private func isSelectable(_ item: MwmMenuItem) -> Bool {
        switch item.action {
        case .separator, .title: return false
        default: return true
        }
    }

    func close() {
        if keyboardGrabbed {
            XUngrabKeyboard(display, 0)
            keyboardGrabbed = false
        }
        surface?.destroy()
        surface = nil
    }

    private static func displayShortcut(_ accelerator: String) -> String {
        guard let range = accelerator.range(of: "<Key>", options: .caseInsensitive) else {
            return accelerator
        }
        let modifiers = accelerator[..<range.lowerBound]
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: "+")
        let key = accelerator[range.upperBound...].trimmingCharacters(in: .whitespaces)
        return modifiers.isEmpty ? key : "\(modifiers)+\(key)"
    }
}
