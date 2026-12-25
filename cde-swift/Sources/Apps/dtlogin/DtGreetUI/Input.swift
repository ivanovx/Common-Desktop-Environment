// Клавиатура и редактиране на едно поле, без X типове.

/// Клавишите, които диалозите различават (стойностите на keysymdef.h).
enum KeySymbol {
    static let backSpace: UInt = 0xFF08, tab: UInt = 0xFF09, enter: UInt = 0xFF0D, escape: UInt = 0xFF1B
    static let home: UInt = 0xFF50, left: UInt = 0xFF51, up: UInt = 0xFF52, right: UInt = 0xFF53
    static let down: UInt = 0xFF54, pageUp: UInt = 0xFF55, pageDown: UInt = 0xFF56, end: UInt = 0xFF57
    static let keypadEnter: UInt = 0xFF8D, delete: UInt = 0xFFFF, leftTab: UInt = 0xFE20
    static let space: UInt = 0x20

    /// KOI8-R 0xC0...0xDF, малките букви; keysym 0x6C0... е в същия ред.
    private static let cyrillic = Array("юабцдефгхийклмнопярстужвьызшэщчъ".unicodeScalars)
    /// keysym 0x6A1... (сръбски, македонски, украински, беларуски)
    private static let otherCyrillic = Array("ђѓёєѕіїјљњћќґўџ".unicodeScalars)

    /// Знакът на клавиша или nil. Подредбата вече е приложена от Xlib.
    static func character(_ symbol: UInt) -> Character? {
        func make(_ value: UInt) -> Character? {
            UInt32(exactly: value).flatMap(Unicode.Scalar.init).map(Character.init)
        }
        func upper(_ scalar: Unicode.Scalar) -> Character? { Character(scalar).uppercased().first }
        switch symbol {
        case 0x20...0x7E, 0xA0...0xFF: return make(symbol)
        case 0x0100_0100...0x0110_FFFF: return make(symbol - 0x0100_0000)
        case 0xFFB0...0xFFB9: return make(symbol - 0xFFB0 + 0x30)
        case 0xFFAA...0xFFAF: return make(symbol - 0xFFAA + 0x2A)
        case 0x6C0...0x6DF: return Character(cyrillic[Int(symbol - 0x6C0)])
        case 0x6E0...0x6FF: return upper(cyrillic[Int(symbol - 0x6E0)])
        case 0x6A1...0x6AF: return Character(otherCyrillic[Int(symbol - 0x6A1)])
        case 0x6B1...0x6BF: return upper(otherCyrillic[Int(symbol - 0x6B1)])
        case 0x20AC: return "€"
        default: return nil
        }
    }
}

struct KeyInput {
    var symbol: UInt
    var shift = false, control = false, alt = false, capsLock = false
}

enum PointerEvent { case press, release, motion, scrollUp, scrollDown }

/// Текст с курсор.
struct TextField {
    static let limit = 256
    private(set) var characters: [Character] = []
    private(set) var cursor = 0

    var text: String {
        get { String(characters) }
        set { characters = Array(newValue.prefix(Self.limit)); cursor = characters.count }
    }

    /// Изтрива паролата и от паметта на масива.
    mutating func wipe() {
        for i in characters.indices { characters[i] = "\0" }
        characters.removeAll()
        cursor = 0
    }

    mutating func place(cursor position: Int) { cursor = max(0, min(position, characters.count)) }

    /// true, ако клавишът е за полето.
    mutating func handle(_ key: KeyInput) -> Bool {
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
        case KeySymbol.backSpace: if cursor > 0 { cursor -= 1; characters.remove(at: cursor) }
        case KeySymbol.delete: if cursor < characters.count { characters.remove(at: cursor) }
        case KeySymbol.left: cursor = max(0, cursor - 1)
        case KeySymbol.right: cursor = min(characters.count, cursor + 1)
        case KeySymbol.home: cursor = 0
        case KeySymbol.end: cursor = characters.count
        default:
            guard let character = KeySymbol.character(key.symbol) else { return false }
            if characters.count < Self.limit { characters.insert(character, at: cursor); cursor += 1 }
        }
        return true
    }
}
