/// Настройките на Format > Settings. В DtEditor подразбиращите се стойности са ляво поле 1 и дясно 72
/// (колони, броени от 1) – предположение, защото диалогът не е част от получения код.
public struct FormatSettings: Equatable, Sendable {
    public var leftMargin = 1
    public var rightMargin = 72
    public var alignment: TextAlignment = .left
    public init(leftMargin: Int = 1, rightMargin: Int = 72, alignment: TextAlignment = .left) {
        self.leftMargin = leftMargin; self.rightMargin = rightMargin; self.alignment = alignment
    }
}
