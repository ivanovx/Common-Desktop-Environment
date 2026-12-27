/// Bits of the `state` of key, button and motion events (X.h).
public enum XModifierMask {
    public static let shift: UInt32 = 1 << 0
    public static let control: UInt32 = 1 << 2
    /// Mod1, which is Alt on every keyboard that CDE knows.
    public static let alt: UInt32 = 1 << 3
    public static let button1: UInt32 = 1 << 8
}
