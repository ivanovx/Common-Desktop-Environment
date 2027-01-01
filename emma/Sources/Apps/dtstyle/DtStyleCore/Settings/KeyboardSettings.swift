// What the dialogs for the keyboard, the mouse, the bell, the screen and the
// windows set, in the form that the session manager and the resources have.

/// `_DT_SM_KEYBOARD_INFO`.
public struct KeyboardSettings: Equatable, Sendable {
    public var clickPercent: Int, repeats: Bool
    public init(clickPercent: Int, repeats: Bool) { (self.clickPercent, self.repeats) = (clickPercent, repeats) }
    /// The first value is a flag field that nobody reads.
    public var property: [Int] { [0, clickPercent, repeats ? 1 : 0] }
}
