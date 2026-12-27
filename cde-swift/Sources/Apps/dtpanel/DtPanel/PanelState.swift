import DtPanelCore
import Foundation

/// What the clock and the monitored files show now. X thread only.
struct PanelState {
    var now = Date()
    var monitors: [String: FileStatus] = [:]
}
