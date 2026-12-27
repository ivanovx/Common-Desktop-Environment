import CCairo
import CDEGeometry
import CX11
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

/// f.rename: edits the window title in place.
final class InstantTitleDialog {
    enum Result {
        case cancel
        case save(String)
        case pending
    }

    private let width = 360
    private let height = 142
    private let blitter: XImageBlitter
    private let root: Window
    private let router: XEventRouter
    private var surface: ControlWindow?
    private var value = ""
    private var keyboardGrabbed = false

    init(blitter: XImageBlitter, root: Window, router: XEventRouter) {
        self.blitter = blitter
        self.root = root
        self.router = router
    }

    deinit { close() }

    var windowID: Window { surface?.window ?? 0 }

    private var field: PixelRect { PixelRect(x: 12, y: 58, width: width - 24, height: 30) }

    func show(value: String, x: Int, y: Int, screenWidth: Int, screenHeight: Int) {
        self.value = value
        if surface == nil {
            let created = ControlWindow(
                blitter: blitter, parent: root, width: width, height: height,
                eventMask: XEventMask.keyPress | XEventMask.buttonPress, router: router
            )
            guard created.isAlive else { return }
            created.paint = { [unowned self] context in paint(context) }
            surface = created
        }
        surface?.move(x: max(8, min(x, screenWidth - width - 8)), y: max(8, min(y, screenHeight - height - 8)))
        surface?.show()
        keyboardGrabbed = XGrabKeyboard(blitter.display, windowID, 0, 1, 1, 0) == 0
        surface?.redraw()
    }

    func render() { surface?.redraw() }

    private func paint(_ context: OpaquePointer) {
        Controls.dialogChrome(context, width: width, height: height, titleHeight: 28, title: "Rename window")
        Controls.label(context, "Window title:", x: 12, y: 51)
        Controls.textField(context, field, text: value)
        Controls.pushButton(context, PixelRect(x: width - 178, y: height - 36, width: 76, height: 25), label: "Cancel")
        Controls.pushButton(context, PixelRect(x: width - 92, y: height - 36, width: 76, height: 25), label: "OK")
    }

    /// Typing only damages the entry field.
    private func fieldChanged() { surface?.redraw(field) }

    func handleKey(_ event: XKeyEvent) -> Result {
        var eventCopy = event
        var keySym: KeySym = 0
        var bytes = [CChar](repeating: 0, count: 64)
        let count = bytes.withUnsafeMutableBufferPointer {
            XLookupString(&eventCopy, $0.baseAddress, Int32($0.count), &keySym, nil)
        }
        switch UInt64(keySym) {
        case 0xff0d, 0xff8d: return .save(value.trimmingCharacters(in: .whitespacesAndNewlines))
        case 0xff1b: return .cancel
        case 0xff08, 0xffff:
            if !value.isEmpty { value.removeLast() }
            fieldChanged()
            return .pending
        default:
            guard count > 0 else { return .pending }
            let input = String(decoding: bytes.prefix(Int(count)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if !input.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                value.append(input)
                fieldChanged()
            }
            return .pending
        }
    }

    func handleButton(x: Int, y: Int) -> Result {
        guard y >= height - 46 else { return .pending }
        if x >= width - 100 { return .save(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if x >= width - 190 { return .cancel }
        return .pending
    }

    func close() {
        if keyboardGrabbed {
            XUngrabKeyboard(blitter.display, 0)
            keyboardGrabbed = false
        }
        surface?.destroy()
        surface = nil
    }
}
