import CDEWork
import Foundation
import XCTest

final class BackgroundWorkTests: XCTestCase {
    func testParallelCallsEveryIndexOnce() {
        for count in [0, 1, 2, 3, 100] {
            let lock = NSLock()
            var seen: [Int] = []
            BackgroundWork.parallel(count) { index in lock.withLock { seen.append(index) } }
            XCTAssertEqual(seen.sorted(), Array(0..<count))
        }
    }

    func testJobsDoNotWaitForEachOther() {
        let first = expectation(description: "first"), second = expectation(description: "second")
        let gate = DispatchSemaphore(value: 0)
        BackgroundWork.run { gate.wait(); first.fulfill() }
        BackgroundWork.run { gate.signal(); second.fulfill() }
        wait(for: [first, second], timeout: 5)
    }

    #if os(Linux)
    /// The reason for this module: no thread is left that ticks.
    func testNothingWakesAfterwards() throws {
        // Another test may have used a global queue before; then there is
        // nothing to see here, so only new threads count.
        func threads() throws -> Set<String> { Set(try FileManager.default.contentsOfDirectory(atPath: "/proc/self/task")) }
        func wakeups(_ thread: String) -> Int {
            let status = (try? String(contentsOfFile: "/proc/self/task/\(thread)/status", encoding: .utf8)) ?? ""
            let line = status.split(separator: "\n").first { $0.hasPrefix("voluntary_ctxt_switches") }
            return line?.split(whereSeparator: \.isWhitespace).last.flatMap { Int($0) } ?? 0
        }
        let before = try threads()
        BackgroundWork.parallel(64) { _ in usleep(1000) }
        BackgroundWork.run {}
        usleep(500_000)
        let new = try threads().subtracting(before)
        let counts = new.map { ($0, wakeups($0)) }
        sleep(3)
        for (thread, count) in counts { XCTAssertLessThan(wakeups(thread) - count, 3) }
    }
    #endif
}
