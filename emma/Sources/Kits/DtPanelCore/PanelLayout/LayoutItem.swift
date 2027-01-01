import EDSGeometry
import Foundation

public struct LayoutItem: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case startButton
        case activeWindow(index: Int)
        case taskPage(backward: Bool)
        case clock
        case workspace(index: Int)
    }
    public var kind: Kind
    public var rect: PixelRect
}
