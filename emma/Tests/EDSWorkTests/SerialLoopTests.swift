import EDSWork
import Foundation
import XCTest

final class SerialLoopTests: XCTestCase {
    func testJobsRunInOrderAndSyncReturnsTheirResult() {
        let loop = SerialLoop()
        nonisolated(unsafe) var numbers: [Int] = []
        for number in 0..<500 { loop.async { numbers.append(number) } }
        XCTAssertEqual(loop.sync { numbers }, Array(0..<500))
        XCTAssertFalse(loop.isCurrent)
        XCTAssertTrue(loop.sync { loop.isCurrent && loop.sync { loop.isCurrent } })
        XCTAssertThrowsError(try loop.sync { throw CocoaError(.fileNoSuchFile) })
    }

    func testManyThreadsAddWithoutLosingAnything() {
        let loop = SerialLoop()
        nonisolated(unsafe) var count = 0
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            for index in 0..<2000 {
                if index % 50 == 0 { loop.sync { count += 1 } } else { loop.async { count += 1 } }
            }
        }
        XCTAssertEqual(loop.sync { count }, 16_000)
    }

    func testSyncNeverKeepsItsClosure() {
        let loop = SerialLoop()
        for index in 0..<5000 { XCTAssertEqual(loop.sync { index }, index) }
        for _ in 0..<500 {
            nonisolated(unsafe) let hits = UnsafeMutablePointer<Int>.allocate(capacity: 8)
            BackgroundWork.parallel(8) { hits[$0] = $0 }
            hits.deallocate()
        }
    }

    func testTimersRunByTheirDeadlinesAndNotWhenCancelled() {
        let loop = SerialLoop()
        let done = expectation(description: "last timer")
        nonisolated(unsafe) var order: [String] = []
        let start = Date()
        loop.after(0.15) { order.append("late"); done.fulfill() }
        let cancelled = loop.after(0.1) { order.append("cancelled") }
        loop.after(0.05) { order.append("early") }
        loop.cancel(cancelled)
        wait(for: [done], timeout: 5)
        XCTAssertEqual(loop.sync { order }, ["early", "late"])
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.15)
    }

    func testReaderRunsUntilItIsCancelled() {
        let loop = SerialLoop(), pipe = Pipe()
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        nonisolated(unsafe) var received: [UInt8] = []
        let token = loop.onRead(descriptor) {
            var byte: UInt8 = 0
            if read(descriptor, &byte, 1) == 1 { received.append(byte) }
        }
        pipe.fileHandleForWriting.write(Data([1, 2, 3]))
        let end = Date().addingTimeInterval(5)
        while loop.sync({ received.count }) < 3, Date() < end { usleep(1000) }
        loop.sync { loop.cancel(token) }
        pipe.fileHandleForWriting.write(Data([4]))
        usleep(50_000)
        XCTAssertEqual(loop.sync { received }, [1, 2, 3])
    }

    func testItsThreadEndsWithTheWork() {
        weak var released: SerialLoop?
        do {
            let loop = SerialLoop()
            released = loop
            loop.sync {}
        }
        let end = Date().addingTimeInterval(5)
        while released != nil, Date() < end { usleep(1000) }
        XCTAssertNil(released)
    }

    func testSignalsArriveInTheLoop() {
        let loop = SerialLoop()
        let done = expectation(description: "both signals")
        done.expectedFulfillmentCount = 2
        nonisolated(unsafe) var numbers = Set<Int32>()
        let watcher = SignalWatcher([SIGUSR1, SIGWINCH], on: loop) { number in
            XCTAssertTrue(loop.isCurrent)
            numbers.insert(number)
            done.fulfill()
        }
        kill(getpid(), SIGUSR1)
        kill(getpid(), SIGWINCH)
        wait(for: [done], timeout: 5)
        XCTAssertEqual(loop.sync { numbers }, [SIGUSR1, SIGWINCH])
        withExtendedLifetime(watcher) {}
    }
}
