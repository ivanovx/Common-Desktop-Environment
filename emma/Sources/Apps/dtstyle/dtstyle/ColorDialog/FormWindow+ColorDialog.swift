import EDSGeometry
import CX11
import MotifControls
import MotifGraphics

extension FormWindow {
    /// OK and Cancel of a small form.
    func addButtons(y: Int, _ finish: @escaping (Bool) -> Void) {
        let left = (surface.width - 2 * 92 - 12) / 2
        add(FormButton(PixelRect(x: left, y: y, width: 92, height: 25), "OK") { finish(true) })
        add(FormButton(PixelRect(x: left + 104, y: y, width: 92, height: 25), "Cancel") { finish(false) })
        defaultAction = { finish(true) }
        cancelAction = { finish(false) }
    }
}
