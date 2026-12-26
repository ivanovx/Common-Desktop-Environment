@testable import DtPerfCore
import XCTest

final class PerfTests: XCTestCase {
    func testReading() {
        XCTAssertEqual(ProcessSample.cpuTicks(stat: "7 (a b) c) S 1 2 3 4 5 6 7 8 9 10 30 12 0 0"), 42)
        XCTAssertNil(ProcessSample.cpuTicks(stat: "broken"))
        var sample = ProcessSample()
        sample.readMemory(smaps: "00-ff ---p [rollup]\nRss:   2048 kB\nPss:   1024 kB\nPrivate_Clean: 100 kB\nPrivate_Dirty: 412 kB\n")
        XCTAssertEqual([sample.rss, sample.pss, sample.privateMemory], [2048, 1024, 512])
        XCTAssertEqual(ProcessSample.field("voluntary_ctxt_switches", in: "a:\t1\nvoluntary_ctxt_switches:\t17\n"), 17)
        let ps = ProcessSample(ps: " 5120  3  900  1:02.50\n")
        XCTAssertEqual(ps?.rss, 5120)
        XCTAssertEqual(ps?.cpuSeconds, 62.5)
        XCTAssertNil(ProcessSample(ps: ""))
    }

    func testOwnProcess() throws {
        let sample = try XCTUnwrap(ProcessSample.take(getpid()))
        XCTAssertGreaterThan(sample.rss, 0)
        XCTAssertGreaterThan(sample.threads, 0)
    }

    func testRegressions() {
        func report(_ memory: Double, _ wakeups: Double) -> PerfReport {
            PerfReport(programs: [ProgramUsage(name: "dtwm", rss: 40, pss: 20, privateMemory: memory, threads: 2,
                                               wakeupsPerSecond: wakeups, cpuPercent: 0)])
        }
        XCTAssertEqual(report(10.5, 0.4).regressions(from: report(10, 0), tolerance: 15), [])
        XCTAssertEqual(report(20, 4).regressions(from: report(10, 0), tolerance: 15).count, 2)
        XCTAssertEqual(PerfReport(programs: []).regressions(from: report(10, 0), tolerance: 15), ["dtwm: does not run"])
    }
}
