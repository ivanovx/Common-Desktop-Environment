import EDSGeometry
import Foundation

public struct LayoutItem: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case handle(left: Bool)
        case sideFrame(left: Bool)
        case startButton
        case fileManager
        case textEditor
        case activeWindow(index: Int)
        case taskPage(backward: Bool)
        case clock
        case control(box: Int, index: Int)
        case subpanelArrow(box: Int, index: Int)
        case switchControl(index: Int)
        case workspace(index: Int)
    }
    public var kind: Kind
    public var rect: PixelRect
}
