/// A dialog that ScreenWindow shows in the middle of the screen.
public protocol ScreenDialog: AnyObject {
    /// With the frame, in logical pixels.
    var size: (width: Int, height: Int) { get }
    /// Draws from (0, 0).
    func draw(_ context: OpaquePointer)
    func key(_ key: KeyInput)
    func pointer(_ event: PointerEvent, x: Int, y: Int)
    /// Set by a change; the window resets it when it has drawn.
    var needsDisplay: Bool { get set }
    /// The window makes the text cursor blink.
    var cursorVisible: Bool { get set }
}
