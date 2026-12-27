import CCairo
import CDEGeometry
import CX11
import MotifControls
import MotifGraphics
import MotifX11

/// f.workspace_presence: choose the workspaces a window occupies.
final class WorkspacePresenceDialog {
    enum Result {
        case cancel
        case apply(Set<Int>?)
        case pending
    }

    private let width = 300
    private let titleHeight = 28
    private let rowHeight = 24
    private let footerHeight = 48
    private let blitter: XImageBlitter
    private let root: Window
    private let router: XEventRouter
    private var surface: ControlWindow?
    private var title = ""
    private var names: [String] = []
    private var current = 0
    private var selected = Set<Int>()
    private var allSelected = false
    private var firstVisible = 0
    private var visibleRows = 1
    private var height = 0

    init(blitter: XImageBlitter, root: Window, router: XEventRouter) {
        self.blitter = blitter
        self.root = root
        self.router = router
    }

    deinit { close() }

    var windowID: Window { surface?.window ?? 0 }

    private var listTop: Int { titleHeight + 38 }
    private var listRect: PixelRect {
        PixelRect(x: 0, y: listTop, width: width, height: visibleRows * rowHeight)
    }
    private var allRow: PixelRect { PixelRect(x: 8, y: 38, width: width - 16, height: 24) }

    func show(
        title: String,
        workspaces: [String],
        current: Int,
        selected: Set<Int>?,
        x: Int,
        y: Int,
        screenWidth: Int,
        screenHeight: Int
    ) {
        self.title = title
        names = workspaces
        self.current = current
        allSelected = selected == nil
        self.selected = selected ?? Set(workspaces.indices)
        let availableListHeight = max(1, screenHeight - 24 - titleHeight - footerHeight - 58)
        visibleRows = max(1, min(names.count, availableListHeight / rowHeight))
        height = titleHeight + 58 + visibleRows * rowHeight + footerHeight
        firstVisible = min(max(0, firstVisible), max(names.count - visibleRows, 0))

        if surface == nil {
            let created = ControlWindow(
                blitter: blitter, parent: root, width: width, height: height,
                eventMask: XEventMask.buttonPress, router: router
            )
            guard created.isAlive else { return }
            created.paint = { [unowned self] context in paint(context) }
            surface = created
        } else {
            surface?.resize(width: width, height: height)
        }
        surface?.move(x: max(8, min(x, screenWidth - width - 8)), y: max(8, min(y, screenHeight - height - 8)))
        surface?.show()
        surface?.redraw()
    }

    func render() { surface?.redraw() }

    private func paint(_ context: OpaquePointer) {
        let style = ControlStyle.standard
        Controls.dialogChrome(context, width: width, height: height, titleHeight: titleHeight, title: title)
        Controls.checkBox(context, x: 14, y: 43, checked: allSelected)
        Controls.label(context, "All workspaces", x: 34, y: 56, size: 12, color: style.listText)

        CairoDrawing.font(context, style.fontFamily, size: 12)
        for row in 0..<visibleRows {
            let index = firstVisible + row
            guard names.indices.contains(index) else { continue }
            let y = listTop + row * rowHeight
            if index == current {
                CairoDrawing.fill(context, PixelRect(x: 8, y: y, width: width - 16, height: rowHeight),
                                  style.rowHighlight)
            }
            Controls.checkBox(context, x: 14, y: Double(y + 5), checked: selected.contains(index))
            CairoDrawing.setSource(context, style.listText)
            cairo_save(context)
            cairo_rectangle(context, 34, Double(y), Double(width - 48), Double(rowHeight))
            cairo_clip(context)
            CairoDrawing.showText(context, names[index], x: 34, y: Double(y + 16))
            cairo_restore(context)
        }

        let footerY = Double(height - footerHeight)
        Controls.horizontalRule(context, x: 8, y: footerY, width: Double(width - 16), color: style.divider)
        Controls.pushButton(context, PixelRect(x: width - 178, y: height - 38, width: 76, height: 25), label: "Cancel")
        Controls.pushButton(context, PixelRect(x: width - 92, y: height - 38, width: 76, height: 25), label: "OK")
    }

    /// Toggling or scrolling only repaints the check marks/list.
    private func selectionChanged() {
        surface?.invalidate(allRow)
        surface?.invalidate(listRect)
        surface?.commit()
    }

    func handleButton(button: UInt32, x: Int, y: Int) -> Result {
        if button == 4 || button == 5 {
            let previous = firstVisible
            firstVisible = button == 4
                ? max(0, firstVisible - 1)
                : min(max(names.count - visibleRows, 0), firstVisible + 1)
            if firstVisible != previous { surface?.redraw(listRect) }
            return .pending
        }
        guard button == 1 else { return .pending }
        if y >= height - 42 {
            if x >= width - 100 { return .apply(allSelected ? nil : selected) }
            if x >= width - 190 { return .cancel }
        }
        if y >= 38, y < 62 {
            allSelected.toggle()
            selected = allSelected
                ? Set(names.indices)
                : Set(names.indices.contains(current) ? [current] : [])
            selectionChanged()
            return .pending
        }
        let row = (y - listTop) / rowHeight
        let index = firstVisible + row
        guard y >= listTop, row >= 0, row < visibleRows, names.indices.contains(index) else {
            return .pending
        }
        if selected.contains(index) {
            selected.remove(index)
        } else {
            selected.insert(index)
        }
        allSelected = selected.count == names.count
        selectionChanged()
        return .pending
    }

    func close() {
        surface?.destroy()
        surface = nil
    }
}
