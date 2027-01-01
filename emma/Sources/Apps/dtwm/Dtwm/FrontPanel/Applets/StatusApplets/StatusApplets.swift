import EDSGeometry
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

/// Glyph, then an optional caption: the common shape of the status applets.
func statusWidth(_ context: OpaquePointer, caption: String?) -> Int {
    guard let caption, !caption.isEmpty else { return 30 }
    return 32 + Int(PanelControls.appletTextWidth(context, caption).rounded(.up)) + 5
}

func drawStatus(_ context: OpaquePointer, _ rect: PixelRect, caption: String?,
                        glyph: (_ x: Double, _ y: Double, _ size: Double) -> Void) {
    PanelControls.appletCell(context, rect)
    glyph(Double(rect.x) + 15, Double(rect.y) + Double(rect.height) / 2, 20)
    if let caption, !caption.isEmpty {
        PanelControls.appletText(context, caption, x: Double(rect.x) + 30, rect: rect)
    }
}
