@testable import DtCalcCore
import XCTest

final class NumberTests: XCTestCase {
    private func n(_ text: String) -> BigNumber { BigNumber(digits: text) }
    private func near(_ a: BigNumber, _ b: String, digits: Int = 52, line: UInt = #line) {
        let b = n(b), limit = b.isZero ? n("1e-\(digits)") : b.magnitude * n("1e-\(digits)")
        XCTAssertLessThan((a - b).magnitude, limit, "\(CalcFormat.exact(a)) is not \(CalcFormat.exact(b))", line: line)
    }

    func testArithmeticIsExactForDecimals() {
        XCTAssertEqual(n("0.1") + n("0.2"), n("0.3"))
        XCTAssertEqual(n("0.1") * BigNumber(10), .one)
        XCTAssertEqual(n("1e20") - n("1e20"), .zero)
        XCTAssertEqual(n("1000000000") - .one, n("999999999"))
        XCTAssertEqual(n("-5") + n("3"), BigNumber(-2))
        XCTAssertEqual(n("123456789012345678901234567890") * n("987654321098765432109876543210"),
                       n("121932631137021795226185032733622923332237463801111263526900"))
    }

    /// Division is checked by the multiplication.
    func testDivision() {
        var seed: UInt64 = 42
        func next(_ limit: UInt64) -> UInt64 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (seed >> 33) % limit
        }
        func random() -> BigNumber { n((0..<40).map { _ in "\(next(10))" }.joined() + "1e-\(next(60))") }
        for _ in 0..<500 {
            let a = random(), b = random()
            XCTAssertLessThan((a / b * b - a).magnitude, a * n("1e-60"))
        }
        near(BigNumber(1) / BigNumber(3), "0.333333333333333333333333333333333333333333333333333333333333", digits: 58)
        XCTAssertEqual(BigNumber(1_000_000_007) / BigNumber(1_000_000_007), .one)
        XCTAssertThrowsError(try BigNumber.divide(.one, .zero))
    }

    func testParts() {
        XCTAssertEqual(n("-12.75").truncated, BigNumber(-12))
        XCTAssertEqual(n("-12.75").fraction, n("-0.75"))
        XCTAssertEqual(n("12345678901.5").truncated.integer, 12_345_678_901)
        XCTAssertEqual(BigNumber(Int.max).double, Double(Int.max))
        XCTAssertEqual(BigNumber(0.1)?.double, 0.1)
        XCTAssertEqual(BigNumber(-1.5e-200)!.double, -1.5e-200, accuracy: 1e-214)
        XCTAssertNil(BigNumber(Double.infinity))
    }

    func testFunctions() throws {
        near(try BigNumber(2).squareRoot(), "1.4142135623730950488016887242096980785696718753769480731766797")
        near(try n("2e-31").squareRoot() * n("2e-31").squareRoot(), "2e-31")
        near(try BigNumber(1).exponential(), "2.7182818284590452353602874713526624977572470936999595749669676")
        near(try BigNumber(2).logarithm(), "0.6931471805599453094172321214581765680755001343602552541206800")
        near(try n("1e-300").decimalLogarithm(), "-300")
        XCTAssertEqual(try BigNumber(1000).decimalLogarithm(), BigNumber(3))
        near(BigNumber(1).arcTangent() * BigNumber(4), "3.1415926535897932384626433832795028841971693993751058209749446")
        near(try n("-7").arcTangent().tangent(), "-7", digits: 50)
        near((BigNumber.pi / BigNumber(6)).sine(), "0.5")
        XCTAssertEqual(BigNumber.pi.sine(), .zero)
        near((BigNumber.pi / BigNumber(3)).cosine(), "0.5")
        XCTAssertThrowsError(try (BigNumber.pi * .half).tangent())
        near(try n("0.5").arcSine() * BigNumber(6), "3.1415926535897932384626433832795028841971693993751058209749446")
        near(try n("1.25").hyperbolicSine().inverseHyperbolicSine(), "1.25", digits: 50)
        near(try n("1.25").hyperbolicCosine().inverseHyperbolicCosine(), "1.25", digits: 50)
        near(try n("0.5").hyperbolicTangent().inverseHyperbolicTangent(), "0.5", digits: 50)
        XCTAssertThrowsError(try BigNumber(2).arcCosine()) { XCTAssertEqual($0 as? CalcError, CalcError("acos DOMAIN error")) }
    }

    func testPowersAndFactorials() throws {
        XCTAssertEqual(try BigNumber(2).power(100), n("1267650600228229401496703205376"))
        XCTAssertEqual(try BigNumber(2).power(-2), n("0.25"))
        near(try BigNumber(2).power(n("0.5")), "1.4142135623730950488016887242096980785696718753769480731766797")
        XCTAssertThrowsError(try BigNumber(-2).power(n("0.5")))
        XCTAssertThrowsError(try BigNumber(10).power(400))
        XCTAssertEqual(try BigNumber(0).factorial(), .one)
        XCTAssertEqual(try BigNumber(20).factorial(), BigNumber(2_432_902_008_176_640_000))
        XCTAssertNoThrow(try BigNumber(170).factorial())
        XCTAssertThrowsError(try BigNumber(171).factorial())
        XCTAssertThrowsError(try n("1.5").factorial())
    }

    func testText() {
        func text(_ value: String, _ base: NumberBase = .decimal, _ notation: Notation = .fixed, _ accuracy: Int = 2) -> String? {
            CalcFormat.text(n(value), base: base, notation: notation, accuracy: accuracy)
        }
        XCTAssertEqual(text("0"), "0.00")
        XCTAssertEqual(text("2.005"), "2.01")
        XCTAssertEqual(text("-1234.5"), "-1234.50")
        XCTAssertEqual(text("0.5", .decimal, .fixed, 0), "1")
        XCTAssertEqual(text("0.001"), "1.00e-3")
        XCTAssertEqual(text("0.0011"), "0.00")
        XCTAssertEqual(text("255", .hexadecimal), "FF.00")
        XCTAssertEqual(text("0.5", .binary), "0.10")
        XCTAssertEqual(text("1e37"), "1.00e+37")
        XCTAssertEqual(text("12345", .decimal, .scientific), "1.23e+4")
        XCTAssertEqual(text("9.999", .decimal, .scientific), "1.00e+1")
        XCTAssertEqual(text("12345", .decimal, .engineering), "12.35e+3")
        XCTAssertEqual(text("0.012", .decimal, .engineering), "12.00e-3")
        XCTAssertEqual(text("1000", .decimal, .engineering), "1.00e+3")
        XCTAssertEqual(CalcFormat.text(n("0.001"), base: .decimal, notation: .fixed, accuracy: 2, showsSmall: false), "0.00")
        XCTAssertNil(CalcFormat.text(n("1e200") * n("1e200"), base: .decimal, notation: .fixed, accuracy: 2))
    }

    func testParsing() {
        XCTAssertEqual(CalcFormat.parse("1.0 +3", base: .decimal), BigNumber(1000))
        XCTAssertEqual(CalcFormat.parse("1.25e-2", base: .decimal), n("0.0125"))
        XCTAssertEqual(CalcFormat.parse("1.0 +", base: .decimal), .one)
        XCTAssertEqual(CalcFormat.parse("FE.8", base: .hexadecimal), n("254.5"))
        XCTAssertEqual(CalcFormat.parse("1.00e+A", base: .hexadecimal), n("1099511627776"))
        XCTAssertNil(CalcFormat.parse("x", base: .decimal))
        XCTAssertNil(CalcFormat.parse("", base: .decimal))
        for value in ["0", "-0.001", "1e-40", "12.5", "1e29", "123e40", "0.000000001"] {
            XCTAssertEqual(CalcFormat.parse(CalcFormat.exact(n(value)), base: .decimal), n(value), value)
        }
        let third = BigNumber.one / BigNumber(3)
        XCTAssertEqual(CalcFormat.parse(CalcFormat.exact(third), base: .decimal), third)
    }
}
