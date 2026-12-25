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

    public private(set) var settings = Settings()
    public private(set) var memory = [BigNumber](repeating: .zero, count: 10)
    /// n, i%, Pv, Pmt, Fv, P/YR.
    public private(set) var financial: [Double] = [0, 0, 0, 0, 0, 12]
    public var constants: [Definition]
    /// The keys of each function; empty for none.
    public var functions = [Definition](repeating: Definition("", ""), count: 10)

    public private(set) var display = "0.00"
    /// The value that the display stands for, with all its digits.
    public private(set) var value = BigNumber.zero
    public private(set) var operatorText = ""
    public private(set) var isInverse = false, isHyperbolic = false
    public private(set) var isError = false
    /// The last key did nothing; the window rings the bell.
    public private(set) var wantsBell = false
    /// "Keys" changes the labels, "Quit" ends: the window does both.
    public private(set) var showsKeys = false, wantsQuit = false
    /// A message of its own, for what does not fit in the display.
    public var notice: String?

    public static let financialNames = ["Term", "%/YR", "PV", "Payment", "FV", "Pmts/YR"]
    public static let errorMark = "CLR"

    // The state of the arithmetic.
    private var result = BigNumber.zero, lastInput = BigNumber.zero
    private var operation: Character?, lastCalculation: Character?
    private var hasNewInput = false, startsNew = true, hasPoint = false, typesExponent = false
    /// The key that waits for another: Sto waits for the register.
    private var pending: Character?, memoryOperation: Character?
    private var lastWasFinancial = false
    /// The result of the last key, when that was Sin, Cos or Tan, for each angle unit.
    private var trigonometric: [AngleUnit: BigNumber]?
    private var depth = 0

    /// An expression in parentheses is only collected until it is whole.
    private struct Expression: Sendable {
        var prefix: String, keys: [Character] = [], open = 0
        var isFirst: Bool
    }
    private var expression: Expression?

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

    private mutating func fail(_ text: String) {
        display = text
        isError = true
        wantsBell = true
        expression = nil
        (pending, memoryOperation) = (nil, nil)
        operatorText = Self.errorMark
    }

    private mutating func show() {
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

    private mutating func typed() {
        value = CalcFormat.parse(display, base: settings.base) ?? .zero
        hasNewInput = true
    }

    private mutating func point() {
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

    // MARK: arithmetic

    private mutating func calculate(_ key: Character) throws {
        if key == "=", lastCalculation == "=" {
            if hasNewInput { result = value } else { value = lastInput }
        }
        if key != "=", lastCalculation == "=" { operation = nil }
        result = try apply(operation, result, value).checked()
        if !(key == "=" && lastCalculation == "=") { lastInput = value }
        value = result
        show()
        (operation, lastCalculation) = (key, key)
        hasNewInput = false
    }

    private func apply(_ operation: Character?, _ a: BigNumber, _ b: BigNumber) throws -> BigNumber {
        switch operation {
        case "+": a + b
        case "-": a - b
        case "x": a * b
        case "/": try BigNumber.divide(a, b)
        case "%": a * b * BigNumber(digits: "0.01")
        case "y": try a.power(b)
        case "&": BigNumber(Int(Self.bits(a) & Self.bits(b)))
        case "|": BigNumber(Int(Self.bits(a) | Self.bits(b)))
        case "^": BigNumber(Int(Self.bits(a) ^ Self.bits(b)))
        case "n": BigNumber(Int(~Self.bits(a) ^ Self.bits(b)))
        case "=": a
        default: b
        }
    }

    /// `ibool`: 32 bits, and 0 for what is far outside.
    private static func bits(_ number: BigNumber) -> UInt32 {
        guard number.magnitude <= BigNumber(68_719_476_736), let whole = number.truncated.integer else { return 0 }
        return UInt32(truncatingIfNeeded: whole)
    }

    private mutating func immediate(_ key: Character) throws {
        switch key {
        case "h": isHyperbolic.toggle(); return
        case "i": isInverse.toggle(); return
        case "C":
            if typesExponent, let sign = display.lastIndex(where: { $0 == "+" || $0 == "-" }) {
                display.replaceSubrange(sign...sign, with: display[sign] == "+" ? "-" : "+")
                return typed()
            }
            let isTyping = !startsNew
            value = -value
            // A number that is being typed can go on.
            if isTyping, !value.isZero {
                display = display.hasPrefix("-") ? String(display.dropFirst()) : "-" + display
                return
            }
        case "I": value = value.truncated
        case control("f"): value = value.fraction
        case control("u"): value = value.magnitude
        case "r": value = try BigNumber.divide(.one, value)
        case "@": value = try (value * value).checked()
        case "s": value = try value.squareRoot()
        case "{": value = try value.exponential()
        case "}": value = try BigNumber(10).power(value)
        case "N": value = try value.logarithm()
        case "G": value = try value.decimalLogarithm()
        case "!": value = try value.factorial()
        case "?": value = BigNumber(Double.random(in: 0..<1)) ?? .zero
        case "~": value = BigNumber(Int(~Self.bits(value)))
        case "[", "]":
            guard value.magnitude <= BigNumber(9_007_199_254_740_991), let whole = value.truncated.integer else {
                throw CalcError("ERR:Num too large for operation")
            }
            value = BigNumber(whole & (key == "[" ? 0xffff : 0xffff_ffff))
        default: wantsBell = true; return
        }
        hasNewInput = true
        show()
    }

    private mutating func trigonometry(_ key: Character) throws {
        let number = value, pi = BigNumber.pi
        let halves: [AngleUnit: BigNumber] = [.degrees: BigNumber(180), .gradients: BigNumber(200), .radians: pi]
        var results: [AngleUnit: BigNumber] = [:]
        if isInverse {
            let angle: BigNumber
            switch (key, isHyperbolic) {
            case (control("c"), false): angle = try number.arcCosine()
            case (control("s"), false): angle = try number.arcSine()
            case (_, false): angle = number.arcTangent()
            case (control("c"), true): angle = try number.inverseHyperbolicCosine()
            case (control("s"), true): angle = try number.inverseHyperbolicSine()
            case (_, true): angle = try number.inverseHyperbolicTangent()
            }
            for (unit, half) in halves { results[unit] = isHyperbolic ? angle : angle * half / pi }
        } else {
            let angle = isHyperbolic ? number : number * pi / halves[settings.angle]!
            let result: BigNumber
            switch (key, isHyperbolic) {
            case (control("c"), false): result = angle.cosine()
            case (control("s"), false): result = angle.sine()
            case (_, false): result = try angle.tangent()
            case (control("c"), true): result = try angle.hyperbolicCosine()
            case (control("s"), true): result = try angle.hyperbolicSine()
            case (_, true): result = try angle.hyperbolicTangent()
            }
            for unit in halves.keys { results[unit] = result }
        }
        value = results[settings.angle]!
        hasNewInput = true
        show()
        if !isError { trigonometric = results }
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

    // MARK: parentheses

    private mutating func open() {
        // A number in front without an operator is multiplied.
        let isFresh = operation == nil && !hasNewInput && value.isZero
        var prefix = ""
        if !isFresh {
            if operation == nil || hasNewInput || operation == "=" {
                do { try calculate("x") } catch { return fail("Error") }
                if isError { return }
            }
            prefix = display + (CalcButtons.find(operation ?? "x", in: settings.mode)?.label ?? "x")
        }
        expression = Expression(prefix: prefix, keys: ["("], open: 1, isFirst: isFresh)
        operatorText = "("
        showExpression()
    }

    private mutating func showExpression() {
        guard let expression else { return }
        let text = expression.prefix + expression.keys.map { key -> String in
            if key != "x", key.isLetter && key.hexDigitValue == nil || (key.asciiValue ?? 32) < 32, let button = CalcButtons.find(key, in: settings.mode) {
                return button.label + " "
            }
            return key.isLetter && key != "x" ? key.uppercased() : String(key)
        }.joined()
        display = String(text.suffix(CalcFormat.maximumDigits))
    }

    private mutating func collect(_ key: Character) throws {
        guard var current = expression else { return }
        switch key {
        case control("h"):
            let last = current.keys.removeLast()
            if last == "(" { current.open -= 1 } else if last == ")" { current.open += 1 }
            guard !current.keys.isEmpty else {
                expression = nil
                operatorText = operation.flatMap { CalcButtons.find($0, in: settings.mode)?.label } ?? ""
                return show()
            }
        case "(":
            current.open += 1
            // "2(3" inside means a product as it does outside.
            if let last = current.keys.last, last.hexDigitValue != nil || last == ")" { current.keys.append("x") }
            current.keys.append(key)
        case ")":
            current.open -= 1
            current.keys.append(key)
        case "=":
            // Closes what is open.
            current.keys += [Character](repeating: ")", count: current.open)
            current.open = 0
        default:
            guard CalcButtons.find(key, in: settings.mode) != nil || current.keys.last.map({ "FARSX#".contains($0) }) == true else {
                wantsBell = true
                return
            }
            current.keys.append(key)
        }
        expression = current
        guard current.open == 0 else { return showExpression() }

        expression = nil
        operatorText = ""
        var keys = current.keys[...]
        keys.removeFirst()
        value = try evaluate(&keys)
        hasNewInput = true
        if operation != nil, operation != "=" {
            value = try apply(operation, result, value).checked()
        }
        (operation, lastCalculation, result, lastInput) = (nil, nil, value, value)
        show()
        if key == "=" { lastCalculation = "=" }
    }

    /// The value of the keys up to the matching parenthesis.
    private mutating func evaluate(_ keys: inout ArraySlice<Character>) throws -> BigNumber {
        var inner = self
        inner.clear()
        while let key = keys.popFirst(), key != ")" {
            if key == "(" {
                inner.value = try inner.evaluate(&keys)
                inner.hasNewInput = true
                inner.show()
            } else {
                inner.press(key)
            }
            if inner.isError { throw CalcError(inner.display) }
        }
        inner.press("=")
        if inner.isError { throw CalcError(inner.display) }
        // Sto and Acc inside count too.
        (memory, settings) = (inner.memory, inner.settings)
        return inner.value
    }
}

// MARK: financial keys

extension CalcEngine {
    /// A key stores the number of the display, unless the last key was a
    /// financial one too: then it computes (`do_business`).
    private mutating func business(_ key: Character) throws {
        func memories(_ body: (BigNumber, BigNumber, BigNumber, BigNumber) throws -> BigNumber) throws {
            value = try body(memory[0], memory[1], memory[2], memory[3])
            hasNewInput = true
            show()
        }
        let computes = lastWasFinancial
        let n = financial[0], i = financial[1], pv = financial[2], payment = financial[3], fv = financial[4]
        let w = 1 + i / (financial[5] * 100), growth = pow(w, n)
        let noSolution = CalcError("ERROR: No Solution")

        func register(_ index: Int, missing: Bool, _ compute: () throws -> Double) throws {
            if computes {
                lastWasFinancial = false
                guard !missing else { throw noSolution }
                guard let number = BigNumber(try compute()) else { throw CalcError() }
                value = number
            }
            // Rates have two digits after the point, as they always had.
            if index == 1 { value = CalcFormat.parse(CalcFormat.fixed(value, base: .decimal, accuracy: 2, limit: 41), base: .decimal) ?? value }
            financial[index] = value.double
            lastWasFinancial = true
            hasNewInput = true
            show()
        }

        switch key {
        case "T":
            try register(0, missing: i == 0 || (pv == 0 && fv == 0) || payment == 0) {
                if w == 1 { return -(fv + pv) / payment }
                return log((payment / (w - 1) - fv) / (pv + payment / (w - 1))) / log(w)
            }
        case control("r"):
            try register(1, missing: n == 0 || (pv == 0 && payment == 0) || (payment == 0 && fv == 0)) {
                try Finance.rate(periods: n, present: pv, payment: payment, future: fv, perYear: financial[5])
            }
        case "p":
            try register(2, missing: n == 0 || i == 0 || payment == 0) {
                w == 1 ? -(fv + n * payment) : -(fv / growth + payment * (growth - 1) / growth / (w - 1))
            }
        case "P":
            try register(3, missing: n == 0 || i == 0 || (pv == 0 && fv == 0)) {
                w == 1 ? -(fv + pv) / n : -(pv * growth + fv) * (w - 1) / (growth - 1)
            }
        case "v":
            try register(4, missing: n == 0 || i == 0 || (pv == 0 && payment == 0)) {
                w == 1 ? -(pv + n * payment) : -(pv * growth + payment * (growth - 1) / (w - 1))
            }
        case "y":
            financial[5] = max(1, value.double.rounded())
            lastWasFinancial = true
            show()
        case "L":
            financial = [0, 0, 0, 0, 0, 12]
            show()
        case control("t"):
            guard i != 0, pv != 0, fv != 0 else {
                notice = "Can't calculate 'Compound Term'\nwithout a non zero interest rate,\na non zero Present value, and\na non zero Future value."
                return
            }
            guard let term = BigNumber(log(fv / pv) / log(1 + i / 1200)) else { throw CalcError() }
            value = term
            lastWasFinancial = true
            hasNewInput = true
            show()
        case control("d"): // cost, salvage, life, period
            try memories { cost, _, life, period in
                guard let periods = period.truncated.integer, periods < 100_000 else { throw CalcError() }
                var book = BigNumber.zero, allowance = BigNumber.zero
                for _ in 0..<max(0, periods) {
                    allowance = try BigNumber.divide((cost - book) * BigNumber(2), life)
                    book = book + allowance
                }
                return allowance
            }
        case control("s"):
            try memories { cost, salvage, life, _ in try BigNumber.divide(cost - salvage, life) }
        case control("y"):
            try memories { cost, salvage, life, period in
                try BigNumber.divide((cost - salvage) * (life - period + .one), life * (life + .one) * .half)
            }
        default: break
        }
    }
}

enum Finance {
    /// The interest rate of a year in percent (`compute_i`).
    static func rate(periods n: Double, present: Double, payment: Double, future: Double, perYear: Double) throws -> Double {
        let flows = [present, payment, future].filter { $0 != 0 }
        let changes = zip(flows, flows.dropFirst()).filter { ($0 > 0) != ($1 > 0) }.count
        if changes == 0 {
            // Both values have the sign of money that one has: their ratio.
            let rate = (pow(future / present, 1 / n) - 1) * perYear * 100
            guard rate.isFinite else { throw CalcError("ERROR: Computation Failed") }
            return rate
        }
        if changes > 1 { throw CalcError("ERROR: Multiple Solutions") }
        if n <= 0 { throw CalcError("ERROR: Term <= 0") }

        /// The balance after the last period for a growth of 1 + r.
        func balance(_ r: Double) -> Double {
            let w = 1 + r
            return abs(r) < 1e-12 ? present + payment * n + future : present * pow(w, n) + payment * (pow(w, n) - 1) / r + future
        }
        // One change of sign is one root above -1: enclose and halve it.
        var low = -0.999_999, high = 1.0
        while balance(low).sign == balance(high).sign {
            high *= 2
            guard high < 1e9, balance(high).isFinite else { throw CalcError("ERROR: Computation Failed") }
        }
        for _ in 0..<200 {
            let middle = (low + high) / 2
            if balance(middle).sign == balance(low).sign { low = middle } else { high = middle }
        }
        return (low + high) / 2 * 100 * perYear
    }
}
