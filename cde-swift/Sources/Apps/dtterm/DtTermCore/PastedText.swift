/// What a paste sends to the program.
public enum PastedText {
    /// Lines end as with the Return key. ESC is left out: with it the text
    /// could end the paste itself and go on as typed commands.
    public static func bytes(_ text: String, isBracketed: Bool) -> [UInt8] {
        var result: [UInt8] = isBracketed ? Array("\u{1b}[200~".utf8) : []
        var previous: UInt8 = 0
        for byte in text.utf8 {
            defer { previous = byte }
            switch byte {
            case 0x0a: if previous != 0x0d { result.append(0x0d) }
            case 0, 0x1b: break
            default: result.append(byte)
            }
        }
        return isBracketed ? result + Array("\u{1b}[201~".utf8) : result
    }
}
