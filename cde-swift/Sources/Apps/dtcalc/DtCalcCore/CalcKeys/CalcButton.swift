/// A key is the character that types it: the same ones are in the
/// functions of .dtcalcrc. `buttons` and `mode_buttons` of calctool.c.
public struct CalcButton: Equatable, Sendable {
    public enum Effect: Sendable {
        /// The operator area shows the key, becomes empty, or stays.
        case shows, clears, keeps
    }

    public let key: Character
    public let label: String
    public let effect: Effect

    init(_ key: Character, _ label: String, _ effect: Effect) { (self.key, self.label, self.effect) = (key, label, effect) }

    /// "^s" for Ctrl+S.
    public var keyName: String {
        guard let code = key.asciiValue else { return String(key) }
        return code == 127 ? "Del" : code < 32 ? "^" + String(UnicodeScalar(code + 96)) : String(key)
    }

    public var isDigit: Bool { key.hexDigitValue != nil && !key.isUppercase }
}
