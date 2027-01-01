/// How CONTENT compares the bytes of a file (`CA_FT_CNT*`).
public enum ContentType: String, CaseIterable, Equatable, Sendable {
    case string, byte, short, long

    public var label: String {
        switch self {
        case .string: "String"
        case .byte: "Byte (Hex)"
        case .short: "Short (Decimal)"
        case .long: "Long (Decimal)"
        }
    }
}
