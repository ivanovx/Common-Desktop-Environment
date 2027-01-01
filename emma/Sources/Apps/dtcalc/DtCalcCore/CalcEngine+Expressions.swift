import Foundation

extension CalcEngine {
    // MARK: parentheses

    mutating func open() {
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

    mutating func collect(_ key: Character) throws {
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
