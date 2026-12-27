import Foundation

/// The calculator without its window: keys go in, and the text of the
/// display comes out (functions.c and the dispatcher of calctool.c).
///
/// There is no precedence: 2 + 3 x 4 = 20. Parentheses change that.
public struct CalcEngine: Sendable {
    public struct Settings: Equatable, Sendable {
        public var base = NumberBase.decimal, notation = Notation.fixed, angle = AngleUnit.degrees, mode = CalcMode.scientific
        public var accuracy = 2
        public init() {}
    }

    /// A constant or a function of the user.
    public struct Definition: Equatable, Sendable {
        public var value: String, comment: String
        public init(_ value: String, _ comment: String) { (self.value, self.comment) = (value, comment) }
    }

    public internal(set) var settings = Settings()
    public internal(set) var memory = [BigNumber](repeating: .zero, count: 10)
    /// n, i%, Pv, Pmt, Fv, P/YR.
    public internal(set) var financial: [Double] = [0, 0, 0, 0, 0, 12]
    public var constants: [Definition]
    /// The keys of each function; empty for none.
    public var functions = [Definition](repeating: Definition("", ""), count: 10)

    public internal(set) var display = "0.00"
    /// The value that the display stands for, with all its digits.
    public internal(set) var value = BigNumber.zero
    public internal(set) var operatorText = ""
    public internal(set) var isInverse = false, isHyperbolic = false
    public internal(set) var isError = false
    /// The last key did nothing; the window rings the bell.
    public internal(set) var wantsBell = false
    /// "Keys" changes the labels, "Quit" ends: the window does both.
    public private(set) var showsKeys = false, wantsQuit = false
    /// A message of its own, for what does not fit in the display.
    public var notice: String?

    public static let financialNames = ["Term", "%/YR", "PV", "Payment", "FV", "Pmts/YR"]
    public static let errorMark = "CLR"

    // The state of the arithmetic.
    var result = BigNumber.zero, lastInput = BigNumber.zero
    var operation: Character?, lastCalculation: Character?
    var hasNewInput = false, startsNew = true, hasPoint = false, typesExponent = false
    /// The key that waits for another: Sto waits for the register.
    private var pending: Character?, memoryOperation: Character?
    var lastWasFinancial = false
    /// The result of the last key, when that was Sin, Cos or Tan, for each angle unit.
    var trigonometric: [AngleUnit: BigNumber]?
    private var depth = 0

    /// An expression in parentheses is only collected until it is whole.
    struct Expression: Sendable {
        var prefix: String, keys: [Character] = [], open = 0
        var isFirst: Bool
    }
    var expression: Expression?

    public init() {
        constants = [
            .init("0.621", "kilometers per hour <=> miles per hour."), .init("1.4142135623", "square root of 2."), .init("2.7182818284", "e."),
            .init("3.1415926535", "pi."), .init("2.54", "centimeters <=> inch."), .init("57.295779513", "degrees in a radian."),
            .init("1048576.0", "2 ^ 20."), .init("0.0353", "grams <=> ounce."), .init("0.948", "kilojoules <=> British thermal units."),
            .init("0.0610", "cubic centimeters <=> cubic inches."),
        ]
    }

    // MARK: settings

    public var isCollecting: Bool { expression != nil }
    /// Which digits the pending key or the base takes.
    public var digitLimit: Int {
        switch pending {
        case "<", ">": 16
        case .some: 10
        case nil: settings.base.value
        }
    }

    public mutating func set(_ change: (inout Settings) -> Void) {
        let old = settings.angle
        change(&settings)
        settings.accuracy = min(max(settings.accuracy, 0), 9)
        // The value of a typed number is in the base in which it was typed.
        if settings.angle != old, let trigonometric { value = trigonometric[settings.angle] ?? value }
        if !isError, expression == nil { show() }
    }

    /// A number from outside: a paste, ASCII conversion, a restored session.
    public mutating func enter(_ number: BigNumber) {
        guard expression == nil else { return }
        if isError { clear() }
        value = number
        hasNewInput = true
        show()
    }

    public mutating func restore(memory: [Int: BigNumber], financial: [Int: Double]) {
        for (index, number) in memory where self.memory.indices.contains(index) { self.memory[index] = number }
        for (index, number) in financial where self.financial.indices.contains(index) { self.financial[index] = number }
    }

    public func text(_ number: BigNumber) -> String {
        CalcFormat.text(number, base: settings.base, notation: settings.notation, accuracy: settings.accuracy, showsSmall: false) ?? "Error"
    }

    /// "0: 0.62 [kilometers per hour <=> miles per hour.]"
    public func label(ofConstant index: Int) -> String {
        let number = CalcFormat.parse(constants[index].value, base: .decimal) ?? .zero
        let shown = CalcFormat.text(number, base: settings.base, notation: settings.notation, accuracy: settings.accuracy) ?? "Error"
        return "\(index): \(shown) [\(constants[index].comment)]"
    }

    public func label(ofFunction index: Int) -> String {
        let function = functions[index]
        return function.value.isEmpty ? "\(index):" : "\(index): \(CalcDefinitions.encode(function.value)) [\(function.comment)]"
    }

    public func label(ofMemory index: Int) -> String { "\(index): \(text(memory[index]))" }

    public func label(ofFinancial index: Int) -> String {
        guard let number = BigNumber(financial[index]) else { return "Error" }
        return index == 5 ? CalcFormat.exact(number) : text(number)
    }

    // MARK: keys

    public mutating func press(_ key: Character) {
        wantsBell = false
        notice = nil
        let key: Character = key == "*" ? "x" : key == "\r" ? "=" : key == "Q" ? "q" : key
        if isError {
            guard ["\u{7f}", "k", "q"].contains(key) else { wantsBell = true; return }
        }
        if key == "k" { showsKeys.toggle(); return }
        // Escape: a key that waits for a number waits no more.
        if key == "\u{1b}" {
            if pending != nil { (pending, memoryOperation, operatorText) = (nil, nil, "") }
            return
        }
        if key == "q" { wantsQuit = true; return }
        do {
            if key == "\u{7f}" { clear() }
            else if expression != nil { try collect(key) }
            else if pending != nil { try finish(key) }
            else if let button = CalcButtons.find(key, in: settings.mode) {
                switch button.effect {
                case .shows: operatorText = button.label
                case .clears: operatorText = ""
                case .keeps: break
                }
                try run(key)
            } else { wantsBell = true }
        } catch {
            fail((error as? CalcError)?.text ?? "Error")
        }
    }

    private mutating func run(_ key: Character) throws {
        let isFinancial = settings.mode == .financial && CalcButtons.mode(.financial).contains { $0.key == key }
        if !isFinancial { lastWasFinancial = false }
        let angles = trigonometric
        trigonometric = nil
        if isFinancial { return try business(key) }
        switch key {
        case "0"..."9", "a", "b", "c", "d", "e", "f": digit(key)
        case ".": point()
        case "E": exponent()
        case control("h"): backspace()
        case "(": open()
        case ")": operatorText = ""
        case "F", "#", "A", "S", "R", "X", "<", ">", "B", "D", "M", "T":
            pending = key
            trigonometric = angles
        case "+", "-", "x", "/", "%", "=", "y", "&", "|", "^", "n": try calculate(key)
        case control("s"), control("c"), control("t"): try trigonometry(key)
        default: try immediate(key)
        }
    }

    mutating func fail(_ text: String) {
        display = text
        isError = true
        wantsBell = true
        expression = nil
        (pending, memoryOperation) = (nil, nil)
        operatorText = Self.errorMark
    }

    mutating func show() {
        guard let text = CalcFormat.text(value, base: settings.base, notation: settings.notation, accuracy: settings.accuracy) else { return fail("Error") }
        display = text
        (startsNew, hasPoint, typesExponent) = (true, false, false)
    }

    public mutating func clear() {
        (value, result, lastInput) = (.zero, .zero, .zero)
        (operation, lastCalculation, pending, memoryOperation, expression, trigonometric) = (nil, nil, nil, nil, nil, nil)
        (isError, isInverse, isHyperbolic, hasNewInput, lastWasFinancial) = (false, false, false, false, false)
        operatorText = ""
        show()
    }

    // MARK: typing

    private mutating func digit(_ key: Character) {
        guard let digit = key.hexDigitValue, digit < settings.base.value else { wantsBell = true; return }
        let text = key.uppercased()
        if startsNew { (display, startsNew) = (text, false) }
        else if display.count < CalcFormat.maximumDigits { display += text }
        else { wantsBell = true }
        typed()
    }

    mutating func typed() {
        value = CalcFormat.parse(display, base: settings.base) ?? .zero
        hasNewInput = true
    }

    mutating func point() {
        guard !hasPoint else { wantsBell = true; return }
        display = startsNew ? "." : display + "."
        (startsNew, hasPoint) = (false, true)
        typed()
    }

    private mutating func exponent() {
        guard !typesExponent else { wantsBell = true; return }
        if startsNew, !hasNewInput || value.isZero { display = "1.0" }
        // Digits after a result belong to the number that is there.
        else if display.contains("e") { wantsBell = true; return }
        else if !display.contains(".") { display += "." }
        display += " +"
        (startsNew, hasPoint, typesExponent) = (false, true, true)
        typed()
    }

    private mutating func backspace() {
        guard !startsNew else { return clear() }
        display.removeLast()
        if typesExponent, !display.contains("+"), !display.contains(" -") {
            typesExponent = false
            display.removeLast()
            operatorText = ""
        }
        if hasPoint, !display.contains(".") { hasPoint = false }
        if display.isEmpty || display == "-" {
            // The operator before the number stays.
            value = .zero
            hasNewInput = false
            show()
        } else { typed() }
    }

    // MARK: keys that wait for another

    private mutating func finish(_ key: Character) throws {
        guard let waiting = pending else { return }
        let index = key.isASCII ? key.wholeNumberValue : nil
        func leave() { // Ends the wait whatever happens.
            pending = nil
            memoryOperation = nil
            operatorText = ""
        }
        switch waiting {
        case "S" where ["+", "-", "x", "/"].contains(key):
            memoryOperation = key
            operatorText = "Sto" + String(key)
            return
        case "S":
            guard let index else { break }
            memory[index] = try apply(memoryOperation, memory[index], value).checked()
        case "R":
            guard let index else { break }
            value = memory[index]
            hasNewInput = true
        case "X":
            guard let index else { break }
            (value, memory[index]) = (memory[index], value)
            hasNewInput = true
        case "#":
            guard let index else { break }
            value = CalcFormat.parse(constants[index].value, base: .decimal) ?? .zero
            hasNewInput = true
        case "A":
            guard let index else { break }
            settings.accuracy = index
        case "F":
            leave()
            guard let index else { wantsBell = true; return }
            return function(index)
        case "<", ">":
            guard let shift = key.hexDigitValue, key.isASCII else { break }
            let bits = Self.bits(value)
            value = BigNumber(Int(waiting == "<" ? bits << UInt32(shift) : bits >> UInt32(shift)))
            lastInput = value
            hasNewInput = true
        case "B":
            if let index = ["b", "o", "d", "h"].firstIndex(of: key) { leave(); set { $0.base = NumberBase.allCases[index] }; return }
        case "D":
            if let index = ["e", "f", "s"].firstIndex(of: key) { leave(); set { $0.notation = Notation.allCases[index] }; return }
        case "T":
            if let index = ["d", "g", "r"].firstIndex(of: key) { leave(); set { $0.angle = AngleUnit.allCases[index] }; return }
        case "M":
            if let index = ["f", "l", "s"].firstIndex(of: key) { leave(); set { $0.mode = CalcMode.allCases[index] }; return }
        default: break
        }
        if index == nil, !(["<", ">"].contains(waiting) && key.hexDigitValue != nil) { wantsBell = true }
        leave()
        // The number that is being typed stays as it is.
        if !(wantsBell && !startsNew) { show() }
    }

    /// Presses the keys of the user's function.
    private mutating func function(_ index: Int) {
        let keys = functions[index].value
        guard !keys.isEmpty, depth < 10 else { wantsBell = depth >= 10; return }
        depth += 1
        let old = self
        for key in keys where !wantsQuit {
            press(key)
            if isError { break }
        }
        // A wrong function changes nothing.
        if isError {
            self = old
            wantsBell = true
        }
        depth -= 1
    }

}
