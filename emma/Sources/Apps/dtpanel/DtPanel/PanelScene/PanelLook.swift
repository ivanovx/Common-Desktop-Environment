import DtPanelCore
import Foundation
import MotifControls

/// How one part of the panel looks: everything that its painting
/// depends on. See `PaintedScene`.
enum PanelLook: Hashable {
    case bar
    case launch(LaunchButtonFace, pressed: Bool)
    case button(label: String, active: Bool, centered: Bool)
    case taskPage(backward: Bool, active: Bool)
    case lcdClock(time: String, date: String)
}
