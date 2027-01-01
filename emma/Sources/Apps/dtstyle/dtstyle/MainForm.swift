import CCairo
import EDSGeometry
import CX11
import DtPanelCore
import DtStyleCore
import DtwmCore
import Foundation
import MotifControls
import MotifGraphics

/// The window with an icon for each dialog (Main.c).
final class MainForm: FormWindow {
    private static let cell = 74, iconSize = 48
    private unowned let app: StyleApp

    init(_ app: StyleApp) {
        self.app = app
        let all = StyleComponent.allCases, margin = 8
        super.init(app.forms, title: "Style Manager", width: all.count * Self.cell + 2 * margin, height: 96)
        place(x: (app.forms.screenWidth - surface.width) / 2, y: 60)
        for (index, component) in all.enumerated() {
            let button = add(FormCanvas(PixelRect(x: margin + index * Self.cell, y: margin, width: Self.cell, height: 80)))
            button.onDraw = { [unowned self, unowned button] in draw(component, in: button, $0, focused: $1) }
            button.onClick = { [unowned app] _, _, _ in app.show(component) }
            button.onKey = { [unowned app] key in
                guard key.symbol == .space else { return false }
                app.show(component)
                return true
            }
        }
        cancelAction = { [unowned app] in app.quit() }
    }

    private func draw(_ component: StyleComponent, in button: FormCanvas, _ cairo: OpaquePointer, focused: Bool) {
        let frame = button.frame, size = Self.iconSize
        if let icon = app.icon(component.icon, size: size, loaded: { [weak button] in button?.redraw() }) {
            cairo_set_source_surface(cairo, icon, Double(frame.x + (frame.width - size) / 2), Double(frame.y + 4))
            cairo_paint(cairo)
        }
        let width = TextLayout.width(component.title, size: 12)
        Controls.label(cairo, component.title, x: Double(frame.x) + ((Double(frame.width) - width) / 2).rounded(), y: Double(frame.y + 70), size: 12)
        if focused { Controls.focusRing(cairo, frame.insetBy(1, 1)) }
    }
}
