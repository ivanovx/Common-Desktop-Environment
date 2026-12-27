import CDEGeometry
import CX11
import MotifGraphics

/// Box with a title around other controls.
public final class FormGroup: FormControl {
    public var title: String { didSet { redraw() } }

    public init(_ frame: PixelRect, _ title: String) {
        self.title = title
        super.init(frame)
    }

    public override func draw(_ context: OpaquePointer, focused: Bool) { Controls.groupBox(context, frame, title: title) }
}
