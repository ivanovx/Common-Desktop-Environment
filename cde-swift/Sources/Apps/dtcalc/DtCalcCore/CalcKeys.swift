public enum CalcMode: Int, CaseIterable, Sendable {
    case financial, logical, scientific
    public var name: String { ["financial", "logical", "scientific"][rawValue] }
    public var label: String { ["Financial", "Logical", "Scientific"][rawValue] }
}

public enum AngleUnit: Int, CaseIterable, Sendable {
    case degrees, gradients, radians
    public var name: String { ["degrees", "gradients", "radians"][rawValue] }
    public var label: String { ["Deg", "Grad", "Rad"][rawValue] }
}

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

public func control(_ letter: Character) -> Character { Character(UnicodeScalar(letter.asciiValue! & 31)) }

public enum CalcButtons {
    /// The keys above the ones of the mode: three rows of four.
    public static let upper: [CalcButton?] = [
        nil, .init("F", "Funcs", .shows), .init("#", "Const", .shows), .init("k", "Keys", .clears),
        .init("I", "Int", .clears), .init(control("f"), "Frac", .clears), .init(control("u"), "Abs", .clears), .init("E", "Exp", .shows),
        .init("A", "Acc", .shows), .init("S", "Sto", .shows), .init("R", "Rcl", .shows), .init("X", "Exch", .shows),
    ]

    /// Those below them: eight rows of four.
    public static let lower: [CalcButton] = [
        .init("r", "1/x", .clears), .init("@", "x²", .clears), .init("s", "Sqrt", .clears), .init("%", "%", .shows),
        .init("(", "(", .shows), .init(")", ")", .shows), .init(control("h"), "Bsp", .keeps), .init("\u{7f}", "Clr", .clears),
        .init("d", "D", .keeps), .init("e", "E", .keeps), .init("f", "F", .keeps), .init("C", "+/-", .clears),
        .init("a", "A", .keeps), .init("b", "B", .keeps), .init("c", "C", .keeps), .init("x", "X", .shows),
        .init("7", "7", .keeps), .init("8", "8", .keeps), .init("9", "9", .keeps), .init("/", "/", .shows),
        .init("4", "4", .keeps), .init("5", "5", .keeps), .init("6", "6", .keeps), .init("-", "-", .shows),
        .init("1", "1", .keeps), .init("2", "2", .keeps), .init("3", "3", .keeps), .init("+", "+", .shows),
        .init("0", "0", .keeps), .init(".", ".", .keeps), .init("=", "=", .clears), .init("q", "Quit", .clears),
    ]

    /// They have no button: base, notation, mode and angle unit.
    static let hidden: [CalcButton] = [.init("B", "Base", .shows), .init("D", "Disp", .shows), .init("M", "Mode", .shows), .init("T", "Trig", .shows)]

    /// At most twelve.
    public static func mode(_ mode: CalcMode) -> [CalcButton] {
        switch mode {
        case .financial: [
            .init("T", "Term", .clears), .init(control("r"), "i%/YR", .clears), .init("p", "PV", .clears), .init("P", "Pmt", .clears),
            .init("v", "FV", .clears), .init("y", "P/YR", .clears), .init("L", "CLR regs", .clears), .init(control("t"), "Ctrm", .clears),
            .init(control("d"), "Ddb", .clears), .init(control("s"), "Sln", .clears), .init(control("y"), "Syd", .clears),
        ]
        case .logical: [
            .init("<", "<", .shows), .init(">", ">", .shows), .init("[", "&16", .clears), .init("]", "&32", .clears),
            .init("|", "Or", .shows), .init("&", "And", .shows), .init("~", "Not", .clears), .init("^", "Xor", .shows),
            .init("n", "Xnor", .shows),
        ]
        case .scientific: [
            .init("i", "Inv", .clears), .init("h", "Hyp", .clears), .init("{", "eˣ", .clears), .init("}", "10ˣ", .clears),
            .init("y", "yˣ", .shows), .init("!", "x!", .clears), .init(control("c"), "Cos", .clears), .init(control("s"), "Sin", .clears),
            .init(control("t"), "Tan", .clears), .init("N", "Ln", .clears), .init("G", "Log", .clears), .init("?", "Rand", .clears),
        ]
        }
    }

    /// The button of a key in a mode. Those of the mode come first, since
    /// "T" is Term in one and the angle unit in another.
    static func find(_ key: Character, in mode: CalcMode) -> CalcButton? {
        self.mode(mode).first { $0.key == key } ?? lower.first { $0.key == key } ?? upper.compactMap { $0 }.first { $0.key == key }
            ?? hidden.first { $0.key == key }
    }
}
