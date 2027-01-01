public struct FocusConfiguration: Sendable {
    public var keyboard: KeyboardFocusPolicy
    public var colormap: ColormapFocusPolicy
    public var autoRaise: Bool
    public var autoRaiseDelayMilliseconds: Int
    public var focusOnMap: Bool

    public init(
        keyboard: KeyboardFocusPolicy = .explicit,
        colormap: ColormapFocusPolicy = .keyboard,
        autoRaise: Bool = false,
        autoRaiseDelayMilliseconds: Int = 0,
        focusOnMap: Bool = true
    ) {
        self.keyboard = keyboard
        self.colormap = colormap
        self.autoRaise = autoRaise
        self.autoRaiseDelayMilliseconds = max(0, autoRaiseDelayMilliseconds)
        self.focusOnMap = focusOnMap
    }
}
