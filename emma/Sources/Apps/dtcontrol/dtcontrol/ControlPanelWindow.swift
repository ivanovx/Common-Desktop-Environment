import CCairo
import EDSGeometry
import CX11
import DtControlCore
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

/// The Control Panel: the pages on the left, the page on the right, as
/// the settings of every desktop have them.
final class ControlPanelWindow: FormWindow {
    static let width = 820, height = 600
    static let sideWidth = 190, rowHeight = 36, iconSize = 24
    /// Where the page starts and how wide it is.
    static let left = sideWidth + 22, contentWidth = width - sideWidth - 44

    unowned let app: ControlApp
    private(set) var page: ControlPage
    private var side: FormCanvas!
    /// The controls of the page shown, removed when another is chosen.
    private var pageControls: [FormControl] = []
    /// Where the next control of the page goes.
    var y = 0
    /// The list opened last.
    var dialog: ChoiceForm?
    /// Runs when the page goes away (timers).
    private var leaving: [() -> Void] = []

    init(_ app: ControlApp, page: ControlPage) {
        self.app = app
        self.page = page
        super.init(app.forms, title: "Control Panel", width: Self.width, height: Self.height)
        place(x: (app.forms.screenWidth - Self.width) / 2, y: max(20, (app.forms.screenHeight - Self.height) / 3))
        side = add(FormCanvas(PixelRect(x: 0, y: 0, width: Self.sideWidth, height: Self.height)))
        side.onDraw = { [unowned self] context, focused in drawSide(context, focused: focused) }
        side.onClick = { [unowned self] _, y, _ in
            let index = (y - 10) / Self.rowHeight
            if ControlPage.allCases.indices.contains(index) { select(ControlPage.allCases[index]) }
        }
        side.onKey = { [unowned self] key in
            let pages = ControlPage.allCases, index = pages.firstIndex(of: page) ?? 0
            switch key.symbol {
            case .up where index > 0: select(pages[index - 1])
            case .down where index < pages.count - 1: select(pages[index + 1])
            default: return false
            }
            return true
        }
        cancelAction = { [unowned app] in app.quit() }
        build()
    }

    // MARK: pages

    /// Another program asked for the Control Panel.
    func present(_ page: ControlPage?) {
        if let page { select(page) }
        show()
        XMapRaised(app.display, window)
        XSetInputFocus(app.display, window, RevertToParent, 0)
        XFlush(app.display)
    }

    func select(_ page: ControlPage) {
        guard page != self.page else { return }
        self.page = page
        build()
    }

    /// dtwm changed the panel settings: the page shows them again.
    func settingsChangedElsewhere() {
        if [.keyboard, .datetime, .panel].contains(page) { build() }
    }

    func build() {
        leaving.forEach { $0() }
        leaving = []
        pageControls.forEach(remove)
        pageControls = []
        rename("Control Panel — " + page.title)
        y = 18
        heading(page.title)
        switch page {
        case .appearance: buildAppearance()
        case .fonts: buildFonts()
        case .cursors: buildCursors()
        case .region: buildRegion()
        case .keyboard: buildKeyboard()
        case .mouse: buildMouse()
        case .sound: buildSound()
        case .display: buildDisplay()
        case .datetime: buildDateTime()
        case .network: buildNetwork()
        case .bluetooth: buildBluetooth()
        case .power: buildPower()
        case .panel: buildPanel()
        case .startup: buildStartup()
        case .about: buildAbout()
        }
        if isShown { surface.redraw() }
    }

    func onLeave(_ action: @escaping () -> Void) { leaving.append(action) }

    // MARK: building blocks

    @discardableResult
    func place<Control: FormControl>(_ control: Control) -> Control {
        pageControls.append(add(control))
        return control
    }

    func heading(_ text: String) {
        place(FormLabel(PixelRect(x: Self.left, y: y, width: Self.contentWidth, height: 24), text, size: 17, bold: true))
        y += 36
    }

    func section(_ text: String) {
        y += 6
        place(FormLabel(PixelRect(x: Self.left, y: y, width: Self.contentWidth, height: 18), text, size: 13, bold: true))
        y += 24
    }

    @discardableResult
    func text(_ text: String, indent: Int = 0) -> FormLabel {
        let label = place(FormLabel(PixelRect(x: Self.left + indent, y: y, width: Self.contentWidth - indent, height: 17), text))
        y += 20
        return label
    }

    /// Lines of text wrapped to the page.
    func paragraph(_ text: String) {
        for line in TextLayout.wrap(text, width: Self.contentWidth - 4, size: 12, lines: 8) { self.text(line) }
        y += 6
    }

    /// Name on the left, value on the right.
    @discardableResult
    func row(_ name: String, _ value: String, nameWidth: Int = 170) -> FormLabel {
        place(FormLabel(PixelRect(x: Self.left, y: y, width: nameWidth, height: 17), name, bold: true))
        let label = place(FormLabel(PixelRect(x: Self.left + nameWidth, y: y, width: Self.contentWidth - nameWidth, height: 17),
                                    value))
        y += 19
        return label
    }

    @discardableResult
    func button(_ label: String, x: Int? = nil, width: Int = 190, enabled: Bool = true,
                action: @escaping () -> Void) -> FormButton {
        let button = place(FormButton(PixelRect(x: x ?? Self.left, y: y, width: width, height: 26), label, action: action))
        button.isEnabled = enabled
        return button
    }

    /// Buttons side by side on one line.
    func buttons(_ items: [(String, () -> Void)], width: Int = 190) {
        for (index, item) in items.enumerated() {
            button(item.0, x: Self.left + index * (width + 10), width: width, action: item.1)
        }
        y += 36
    }

    @discardableResult
    func checkBox(_ label: String, on: Bool, enabled: Bool = true, change: @escaping (Bool) -> Void) -> FormCheckBox {
        let box = place(FormCheckBox(PixelRect(x: Self.left, y: y, width: Self.contentWidth, height: 22), label, isOn: on))
        box.isEnabled = enabled
        box.onChange = { [unowned box] in change(box.isOn) }
        y += 26
        return box
    }

    @discardableResult
    func option(_ title: String, _ labels: [String], selected: Int, change: @escaping (Int) -> Void) -> FormOptionMenu {
        place(FormLabel(PixelRect(x: Self.left, y: y + 5, width: 170, height: 17), title))
        let menu = place(FormOptionMenu(PixelRect(x: Self.left + 170, y: y, width: 260, height: 28), labels, selected: selected))
        menu.onChange = change
        y += 38
        return menu
    }

    // MARK: drawing the side bar

    private func drawSide(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard
        CairoDrawing.fill(context, PixelRect(x: 0, y: 0, width: Self.sideWidth, height: Self.height), style.windowLight)
        CairoDrawing.fill(context, PixelRect(x: Self.sideWidth - 1, y: 0, width: 1, height: Self.height), style.divider)
        for (index, item) in ControlPage.allCases.enumerated() {
            let rect = PixelRect(x: 6, y: 10 + index * Self.rowHeight, width: Self.sideWidth - 13, height: Self.rowHeight - 4)
            if item == page {
                CairoDrawing.fill(context, rect, style.rowHighlight)
                CairoDrawing.fill(context, PixelRect(x: rect.x, y: rect.y, width: 3, height: rect.height), style.focus)
                if focused { Controls.focusRing(context, rect) }
            }
            let iconY = rect.y + (rect.height - Self.iconSize) / 2
            if let icon = app.icon(item.icon, size: Self.iconSize, loaded: { [weak side] in side?.redraw() }) {
                cairo_set_source_surface(context, icon, Double(rect.x + 10), Double(iconY))
                cairo_paint(context)
            }
            Controls.label(context, item.title, x: Double(rect.x + 18 + Self.iconSize), y: Double(rect.y + rect.height / 2 + 5),
                           size: 12, bold: item == page)
        }
    }
}
