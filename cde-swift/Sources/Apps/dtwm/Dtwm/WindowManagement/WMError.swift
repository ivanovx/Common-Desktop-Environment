import DtPanelCore
import DtwmCore
import Foundation

enum WMError: Error, CustomStringConvertible {
    case displayUnavailable(String?)
    case anotherWindowManager
    case visualUnavailable
    case rootSelectionFailed(UInt8)

    var description: String {
        switch self {
        case .displayUnavailable(let name):
            return "cannot open X display \(name ?? ProcessInfo.processInfo.environment["DISPLAY"] ?? "(unset)")"
        case .anotherWindowManager:
            return "another window manager already owns the X11 root window"
        case .visualUnavailable:
            return "cannot obtain the default X11 visual"
        case .rootSelectionFailed(let code):
            return "X11 rejected root-window event selection (error code \(code))"
        }
    }
}
