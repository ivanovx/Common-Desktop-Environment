import CCairo
import CX11
import DtwmCore

final class PopupMenu {
    private(set) var window: Window
    private let display: OpaquePointer
    private let visual: UnsafeMutablePointer<Visual>
    private let menu: MwmMenu
    private let itemHeight = 24
    private let width = 240
    private var selectedIndex: Int?
    private var keyboardGrabbed = false

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, menu: MwmMenu) {
        self.display = display
        self.visual = visual
        self.menu = menu
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display,
            root,
            0,
            0,
            UInt32(width),
            UInt32(menu.items.count * itemHeight + 4),
            0,
            0,
            X11WindowClass.inputOutput,
            visual,
            1 << 9,
            &attributes
        )
        if window != 0 { XSelectInput(display, window, 1 << 0 | 1 << 2 | 1 << 6 | 1 << 15) }
    }

    func show(at x: Int, y: Int) -> Bool {
        guard window != 0 else { return false }
        XMoveWindow(display, window, Int32(x), Int32(y))
        XMapRaised(display, window)
        keyboardGrabbed = XGrabKeyboard(display, window, 0, 1, 1, 0) == 0
        render()
        return keyboardGrabbed
    }

    func render(highlighted: Int? = nil) {
        guard window != 0 else { return }
        if let highlighted, selectedIndex == highlighted { return }
        if let highlighted { selectedIndex = highlighted }
        let highlighted = selectedIndex
        let height = menu.items.count * itemHeight + 4
        guard let drawing = CairoXlibContext(
            display: display, drawable: window, visual: visual,
            width: Int32(width), height: Int32(height)
        ) else { return }
        let surface = drawing.surface
        let context = drawing.context

        cairo_set_source_rgb(context, 0.91, 0.92, 0.93)
        cairo_rectangle(context, 0, 0, Double(width), Double(height))
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.99, 0.99, 0.99)
        cairo_move_to(context, 1, Double(height - 1))
        cairo_line_to(context, 1, 1)
        cairo_line_to(context, Double(width - 1), 1)
        cairo_set_line_width(context, 2)
        cairo_stroke(context)
        cairo_set_source_rgb(context, 0.40, 0.42, 0.44)
        cairo_move_to(context, Double(width - 1), 1)
        cairo_line_to(context, Double(width - 1), Double(height - 1))
        cairo_line_to(context, 1, Double(height - 1))
        cairo_stroke(context)

        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
        cairo_set_font_size(context, 12)
        for (index, item) in menu.items.enumerated() {
            let y = Double(2 + index * itemHeight)
            if case .separator = item.action {
                cairo_set_source_rgb(context, 0.66, 0.68, 0.70)
                cairo_move_to(context, 8, y + Double(itemHeight) / 2)
                cairo_line_to(context, Double(width - 8), y + Double(itemHeight) / 2)
                cairo_set_line_width(context, 1)
                cairo_stroke(context)
                continue
            }
            if index == highlighted {
                cairo_set_source_rgb(context, 0.31, 0.43, 0.56)
                cairo_rectangle(context, 3, y + 1, Double(width - 6), Double(itemHeight - 2))
                cairo_fill(context)
            }
            cairo_set_source_rgb(context, index == highlighted ? 1 : 0.12, index == highlighted ? 1 : 0.13, index == highlighted ? 1 : 0.15)
            item.label.withCString {
                cairo_move_to(context, 12, y + 18)
                cairo_show_text(context, $0)
            }
            if let mnemonic = item.mnemonic,
               let range = item.label.range(of: mnemonic, options: .caseInsensitive) {
                var prefixExtents = cairo_text_extents_t()
                var mnemonicExtents = cairo_text_extents_t()
                String(item.label[..<range.lowerBound]).withCString {
                    cairo_text_extents(context, $0, &prefixExtents)
                }
                String(item.label[range]).withCString {
                    cairo_text_extents(context, $0, &mnemonicExtents)
                }
                let underlineX = 12 + prefixExtents.x_advance
                cairo_move_to(context, underlineX, y + 19)
                cairo_line_to(context, underlineX + mnemonicExtents.x_advance, y + 19)
                cairo_set_line_width(context, 1)
                cairo_stroke(context)
            }
            if let accelerator = item.accelerator {
                let shortcut = displayShortcut(accelerator)
                cairo_set_font_size(context, 10)
                var extents = cairo_text_extents_t()
                shortcut.withCString { cairo_text_extents(context, $0, &extents) }
                shortcut.withCString {
                    cairo_move_to(context, Double(width) - 12 - extents.width, y + 17)
                    cairo_show_text(context, $0)
                }
                cairo_set_font_size(context, 12)
            }
        }
        cairo_surface_flush(surface)
    }

    func item(at y: Int) -> MwmMenuItem? {
        guard y >= 2 else { return nil }
        let index = (y - 2) / itemHeight
        guard menu.items.indices.contains(index) else { return nil }
        return menu.items[index]
    }

    func itemIndex(at y: Int) -> Int? {
        guard y >= 2 else { return nil }
        let index = (y - 2) / itemHeight
        return menu.items.indices.contains(index) ? index : nil
    }

    func selectNext(backward: Bool) {
        let selectable = menu.items.indices.filter { isSelectable(menu.items[$0]) }
        guard !selectable.isEmpty else { return }
        if let selectedIndex, let current = selectable.firstIndex(of: selectedIndex) {
            let next = (current + (backward ? selectable.count - 1 : 1)) % selectable.count
            self.selectedIndex = selectable[next]
        } else {
            selectedIndex = backward ? selectable.last : selectable.first
        }
        render()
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
        guard window != 0 else { return }
        if keyboardGrabbed {
            XUngrabKeyboard(display, 0)
            keyboardGrabbed = false
        }
        XDestroyWindow(display, window)
        window = 0
    }

    private func displayShortcut(_ accelerator: String) -> String {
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
