@testable import EDSWork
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

    func testManyJobsAreBounded() {
        let lock = NSLock()
        var running = 0, most = 0
        let done = expectation(description: "done")
        done.expectedFulfillmentCount = 50
        for _ in 0..<50 {
            BackgroundWork.run {
                lock.withLock { running += 1; most = max(most, running) }
                usleep(2000)
                lock.withLock { running -= 1 }
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 10)
        XCTAssertLessThanOrEqual(most, BackgroundWork.maximumJobs)
        XCTAssertGreaterThan(most, 1)
    }

    func testParallelCallersShareTheHelpers() {
        let lock = NSLock()
        var running = 0, most = 0, calls = 0
        let callers = 3
        let done = expectation(description: "done")
        done.expectedFulfillmentCount = callers
        for _ in 0..<callers {
            BackgroundWork.dedicated {
                BackgroundWork.parallel(20) { _ in
                    lock.withLock { running += 1; most = max(most, running); calls += 1 }
                    usleep(1000)
                    lock.withLock { running -= 1 }
                }
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(calls, 20 * callers)
        XCTAssertLessThanOrEqual(most, callers + BackgroundWork.maximumHelpers)
    }

    /// What waits for other work must not take the place of that work.
    func testDedicatedWorkDoesNotBlockJobs() {
        let gate = DispatchSemaphore(value: 0)
        for _ in 0..<BackgroundWork.maximumJobs * 2 { BackgroundWork.dedicated { gate.wait(); gate.signal() } }
        let done = expectation(description: "done")
        BackgroundWork.run { done.fulfill() }
        wait(for: [done], timeout: 5)
        gate.signal()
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
