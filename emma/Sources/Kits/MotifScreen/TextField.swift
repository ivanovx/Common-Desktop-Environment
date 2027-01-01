import MotifX11

/// Текст с курсор.
public struct TextField {
    public init() {}

    static let limit = 256
    public private(set) var characters: [Character] = []
    public private(set) var cursor = 0

    public var text: String {
        get { String(characters) }
        set { characters = Array(newValue.prefix(Self.limit)); cursor = characters.count }
    }

    /// Изтрива паролата и от паметта на масива.
    public mutating func wipe() {
        for i in characters.indices { characters[i] = "\0" }
        characters.removeAll()
        cursor = 0
    }

    public mutating func place(cursor position: Int) { cursor = max(0, min(position, characters.count)) }

    /// true, ако клавишът е за полето.
    public mutating func handle(_ key: KeyInput) -> Bool {
        if key.alt { return false }
        if key.control {
            switch key.symbol {
            case 0x75, 0x55: characters.removeSubrange(0..<cursor); cursor = 0   // Ctrl+U
            case 0x6B, 0x4B: characters.removeSubrange(cursor...)                // Ctrl+K
            case 0x61, 0x41: cursor = 0
            case 0x65, 0x45: cursor = characters.count
            default: return false
            }
            return true
        }
        switch key.symbol {
        case XKey.backSpace: if cursor > 0 { cursor -= 1; characters.remove(at: cursor) }
        case XKey.delete: if cursor < characters.count { characters.remove(at: cursor) }
        case XKey.left: cursor = max(0, cursor - 1)
        case XKey.right: cursor = min(characters.count, cursor + 1)
        case XKey.home: cursor = 0
        case XKey.end: cursor = characters.count
        default:
            guard let character = KeySymbolText.character(for: key.symbol) else { return false }
            if characters.count < Self.limit { characters.insert(character, at: cursor); cursor += 1 }
        }
        return true
    }
}
