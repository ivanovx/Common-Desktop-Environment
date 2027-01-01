public struct KeyInput {
    public var symbol: UInt
    public var shift = false, control = false, alt = false, capsLock = false

    public init(symbol: UInt, shift: Bool = false, control: Bool = false, alt: Bool = false, capsLock: Bool = false) {
        self.symbol = symbol
        (self.shift, self.control, self.alt, self.capsLock) = (shift, control, alt, capsLock)
    }
}
