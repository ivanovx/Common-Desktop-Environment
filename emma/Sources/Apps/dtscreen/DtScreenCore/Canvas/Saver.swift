/// One saver in one window.
public protocol Saver: AnyObject {
    /// Draws the next picture. `now` is in seconds, from any moment on.
    func draw(on canvas: Canvas, now: Double)
}
