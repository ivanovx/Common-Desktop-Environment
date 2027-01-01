import CCairo
import EDSGeometry
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

extension PanelApp {
    // MARK: - Repainting

    /// Paints the parts of the panel that do not look as they did.
    func redraw() {
        needsRedraw = false
        let damage = scene.update(to: panelParts(), in: PixelRect(x: 0, y: 0, width: windowWidth, height: windowHeight))
        paint(scene, damage, on: canvas)
    }

    private func paint(_ scene: PaintedScene<PanelLook>, _ damage: [PixelRect], on canvas: PixmapCanvas) {
        guard !damage.isEmpty else { return }
        scene.forEachPart(in: damage) { part, areas in
            canvas.clipped(to: areas) { draw(part.look, in: part.frame, on: canvas) }
        }
        canvas.present(damage)
    }

    // MARK: - Parts

    /// Panel button, one pixel inside its cell so neighbours stay apart.
    private func drawButton(_ r: PixelRect, label: String = "", active: Bool, centered: Bool = true, on canvas: PixmapCanvas) {
        canvas.withCairo { context in
            PanelControls.button(context, r.insetBy(1, 1), label: label, active: active, centered: centered)
        }
    }

    private func drawArrow(in r: PixelRect, _ direction: PanelControls.ArrowDirection, on canvas: PixmapCanvas) {
        canvas.withCairo { context in
            PanelControls.arrow(context, x: Double(r.x) + Double(r.width) / 2,
                                y: Double(r.y) + Double(r.height) / 2, direction)
        }
    }

    private func draw(_ look: PanelLook, in r: PixelRect, on canvas: PixmapCanvas) {
        switch look {
        case .bar:
            canvas.withCairo { PanelControls.bar($0, r) }

        case .launch(_, let pressed):
            // Shared with dtwm's front panel: orange button, S-curved right edge.
            canvas.withCairo { PanelControls.launchButton($0, r, launchContent, pressed: pressed) }

        case .button(let label, let active, let centered):
            drawButton(r, label: label, active: active, centered: centered, on: canvas)

        case .taskPage(let backward, let active):
            drawButton(r, active: active, on: canvas)
            drawArrow(in: r, backward ? .left : .right, on: canvas)

        case .lcdClock(let time, let date):
            // Two-line clock shared with dtwm: LCD time above weekday, date, year.
            let face = PixelRect(x: r.x + 3, y: 3, width: max(1, r.width - 6), height: r.height - 6)
            canvas.withCairo { PanelControls.lcdClock($0, face, time: time, date: date) }
        }
    }
}
