import Foundation
import MotifControls

/// The picture inside a control.
enum ControlFace: Hashable {
    /// Angles of the hands.
    case clock(hour: Double, minute: Double)
    case date([String])
    case busy(Bool)
    case icon(String?, fallback: String, mail: Bool)
}
