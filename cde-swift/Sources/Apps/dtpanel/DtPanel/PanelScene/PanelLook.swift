import DtPanelCore
import Foundation
import MotifControls

/// How one part of the panel or of a subpanel looks: everything that its
/// painting depends on. See `PaintedScene`.
enum PanelLook: Hashable {
    case bar
    case handle
    case sideFrame
    case launch(LaunchButtonFace, pressed: Bool)
    case launcher(icon: String, label: String, pressed: Bool)
    case button(label: String, active: Bool, centered: Bool)
    case taskPage(backward: Bool, active: Bool)
    case upArrow
    case lcdClock(time: String, date: String)
    case control(ControlFace, label: String?, pressed: Bool)

    case subpanel
    case subpanelTitle(String)
    case subpanelCell(icon: String?, name: String, label: String?, hover: Bool)
    case subpanelFrame
}
