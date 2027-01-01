@testable import MotifDesktop
import XCTest

final class IconBudgetTests: XCTestCase {
    func testLeastRecentlyUsedGoFirst() {
        let late = IconBudget.grace * 2
        var budget = IconBudget(limit: 100)
        XCTAssertEqual(budget.add("a", bytes: 50, now: 0), [])
        XCTAssertEqual(budget.add("b", bytes: 50, now: 1), [])
        budget.touch("a", now: 2)
        XCTAssertEqual(budget.add("c", bytes: 50, now: late), ["b"])
        XCTAssertEqual(budget.total, 100)
    }

    func testIconsInUseStay() {
        var budget = IconBudget(limit: 100)
        XCTAssertEqual(budget.add("a", bytes: 80, now: 0), [])
        XCTAssertEqual(budget.add("b", bytes: 80, now: 1), [], "both were just used")
        XCTAssertEqual(budget.total, 160)
    }
}
