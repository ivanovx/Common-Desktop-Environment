import Foundation

// MARK: financial keys

extension CalcEngine {
    /// A key stores the number of the display, unless the last key was a
    /// financial one too: then it computes (`do_business`).
    mutating func business(_ key: Character) throws {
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
