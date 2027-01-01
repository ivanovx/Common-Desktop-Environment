import Foundation

extension CalcEngine {
    // MARK: arithmetic

    mutating func calculate(_ key: Character) throws {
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

    func apply(_ operation: Character?, _ a: BigNumber, _ b: BigNumber) throws -> BigNumber {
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
    static func bits(_ number: BigNumber) -> UInt32 {
        guard number.magnitude <= BigNumber(68_719_476_736), let whole = number.truncated.integer else { return 0 }
        return UInt32(truncatingIfNeeded: whole)
    }

    mutating func immediate(_ key: Character) throws {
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

    mutating func trigonometry(_ key: Character) throws {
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
}
