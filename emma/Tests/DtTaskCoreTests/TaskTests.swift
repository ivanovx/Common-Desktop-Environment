import Foundation
import XCTest
@testable import DtTaskCore

final class TaskTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        root = NSTemporaryDirectory() + "dttask-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: root) }

    private func write(_ path: String, _ text: String) throws {
        let file = URL(fileURLWithPath: root + path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func process(_ pid: Int32, name: String = "a", user: UInt32 = 1000, memory: Int = 0, cpuTime: Double = 0,
                         start: Int = 1, isKernel: Bool = false) -> ProcessEntry {
        ProcessEntry(identity: ProcessIdentity(pid: pid, start: start), name: name, command: name, user: user, state: "S",
                     memory: memory, swap: 0, cpuTime: cpuTime, isKernel: isKernel)
    }

    // MARK: Linux

    func testReadsProcess() throws {
        try write("/proc/42/stat", "42 (web (x) helper) S 1 42 42 0 -1 4194560 1 2 3 4 150 50 0 0 20 0 5 0 9876 1000 200\n")
        try write("/proc/42/status", "Name:\tweb\nUid:\t1000\t0\t0\t0\nVmRSS:\t  2048 kB\nVmSwap:\t     512 kB\n")
        try write("/proc/42/cmdline", "/usr/bin/web\0--flag\0two words\0")
        let reader = ProcReader(files: SystemFiles(root: root), ticksPerSecond: 100)
        XCTAssertEqual(reader.pids, [42])
        let entry = try XCTUnwrap(reader.entry(42))
        XCTAssertEqual(entry.identity, ProcessIdentity(pid: 42, start: 9876))
        XCTAssertEqual(entry.name, "web (x) helper")
        XCTAssertEqual(entry.command, "/usr/bin/web --flag two words")
        XCTAssertEqual(entry.user, 0, "the effective user counts")
        XCTAssertEqual(entry.memory, 2048 * 1024)
        XCTAssertEqual(entry.swap, 512 * 1024)
        XCTAssertEqual(entry.cpuTime, 2)
        XCTAssertFalse(entry.isKernel)
        XCTAssertNil(reader.entry(43))
    }

    func testKernelThreadCannotBeEnded() throws {
        try write("/proc/7/stat", "7 (kworker/0:1) I 2 0 0 0 -1 69238880 0 0 0 0 0 0 0 0 20 0 1 0 5 0 0\n")
        try write("/proc/7/status", "Uid:\t0\t0\t0\t0\n")
        try write("/proc/7/cmdline", "")
        let entry = try XCTUnwrap(ProcReader(files: SystemFiles(root: root)).entry(7))
        XCTAssertTrue(entry.isKernel)
        XCTAssertFalse(entry.canEnd)
        XCTAssertEqual(entry.command, "[kworker/0:1]")
    }

    func testLongNameComesFromCommand() {
        XCTAssertEqual(ProcReader.fullName("gnome-terminal-", command: "/usr/libexec/gnome-terminal-server --x"), "gnome-terminal-server")
        XCTAssertEqual(ProcReader.fullName("sh", command: "/bin/sh-long"), "sh")
    }

    func testProcessorsAndMemory() throws {
        let old = try XCTUnwrap(ProcessorTimes(stat: "cpu  100 0 100 700 100 0 0 0 50 0\ncpu0 1 2 3 4\n"))
        let new = try XCTUnwrap(ProcessorTimes(stat: "cpu  150 0 150 750 150 0 0 0 90 0\n"))
        XCTAssertEqual(try XCTUnwrap(new.usage(since: old)), 50, accuracy: 0.01)
        XCTAssertNil(new.usage(since: new))
        let memory = MemoryUsage.linux("MemTotal:  1000 kB\nMemFree: 10 kB\nMemAvailable:  400 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n")
        XCTAssertEqual(memory.memory, UsedAmount(used: 600 * 1024, total: 1000 * 1024))
        XCTAssertEqual(memory.swap?.total, 0)
    }

    func testUsageIsShareOfAllProcessors() {
        var now = [process(1, cpuTime: 12), process(2, cpuTime: 5), process(3, cpuTime: 9, start: 2)]
        let old = [process(1, cpuTime: 10), process(3, cpuTime: 1, start: 1)]
        // 2 s on 4 processors.
        TaskSampler.setUsage(&now, since: Dictionary(uniqueKeysWithValues: old.map { ($0.identity, $0) }), seconds: 8)
        XCTAssertEqual(now.map(\.cpu), [25, 0, 0], "a new process, also with an old number, starts at zero")
    }

    func testSamplesThisSystem() throws {
        let sampler = TaskSampler()
        _ = sampler.sample()
        let sample = sampler.sample()
        let own = try XCTUnwrap(sample.processes.first { $0.pid == getpid() })
        XCTAssertEqual(own.user, UInt32(geteuid()))
        XCTAssertGreaterThan(own.memory, 1_000_000)
        XCTAssertTrue(TaskSampler.isRunning(own.identity))
        XCTAssertFalse(TaskSampler.isRunning(ProcessIdentity(pid: own.pid, start: own.identity.start + 1)))
        XCTAssertGreaterThan(sample.usage.memory?.used ?? 0, 0)
    }

    // MARK: FreeBSD

    func testParsesPS() {
        let output = """
            0     0     0 DLs      64   1:02.50 Sat Dec 27 08:00:00 2026     [kernel]
           11     0     0 RNL      64 900:00.00 Sat Dec 27 08:00:00 2026     [idle]
            1     0     0 ILs    1200   0:00.02 Sat Dec 27 08:00:01 2026     /sbin/init
         1234     1  1001 S     20480 1-02:03:04.50 Sun Dec  7 09:10:11 2026 /usr/local/bin/dtwm -display :0
        """
        let entries = PSReader.parse(output)
        XCTAssertEqual(entries.map(\.name), ["kernel", "init", "dtwm"])
        XCTAssertEqual(entries.map(\.canEnd), [false, false, true])
        XCTAssertEqual(entries[0].cpuTime, 62.5)
        XCTAssertEqual(entries[2].cpuTime, 93_784.5)
        XCTAssertEqual(entries[2].command, "/usr/local/bin/dtwm -display :0")
        XCTAssertEqual(entries[2].memory, 20480 * 1024)
        XCTAssertNil(entries[2].swap)
    }

    func testParsesSwapinfo() {
        let output = "Device          1K-blocks     Used    Avail Capacity\n/dev/ada0p2       4096     1024     3072    25%\n"
            + "/dev/ada1p2       4096        0     4096     0%\nTotal             8192     1024     7168    13%\n"
        XCTAssertEqual(MemoryUsage.swap(swapinfo: output), UsedAmount(used: 1024 * 1024, total: 8192 * 1024))
    }

    func testZFSCacheIsNotInUse() {
        XCTAssertEqual(MemoryUsage.reclaimable(arc: 5_000, minimum: 1_000), 4_000)
        XCTAssertEqual(MemoryUsage.reclaimable(arc: 500, minimum: 1_000), 0)
        XCTAssertEqual(MemoryUsage.reclaimable(arc: nil, minimum: nil), 0)
    }

    func testReadsGraphicsOfFreeBSD() {
        var asleep = 1_000
        var reader = GraphicsReader(files: SystemFiles(root: root), nvidia: nil) { name in
            switch name {
            case "sys.device.drmn0.gpu_busy_percent": "12\n"
            case "sys.class.drm.card1.gt.gt0.rc6_residency_ms": "\(asleep)\n"
            default: nil
            }
        }
        XCTAssertEqual(reader.read(time: 10), [GraphicsUsage(name: "AMD", percent: 12)])
        asleep = 2_500
        XCTAssertEqual(reader.read(time: 12).last, GraphicsUsage(name: "Intel", percent: 25))
    }

    // MARK: graphics

    func testReadsGraphics() throws {
        try write("/sys/class/drm/card0/device/gpu_busy_percent", "37\n")
        try write("/sys/class/drm/card0/device/mem_info_vram_used", "1000\n")
        try write("/sys/class/drm/card0/device/mem_info_vram_total", "4000\n")
        try write("/sys/class/drm/card1/gt/gt0/rc6_residency_ms", "10000\n")
        try write("/sys/class/drm/card1-HDMI-A-1/status", "connected\n")
        var reader = GraphicsReader(files: SystemFiles(root: root), nvidia: nil)
        let amd = GraphicsUsage(name: "AMD", percent: 37, memory: UsedAmount(used: 1000, total: 4000))
        XCTAssertEqual(reader.read(time: 100), [amd])
        try write("/sys/class/drm/card1/gt/gt0/rc6_residency_ms", "11500\n")
        XCTAssertEqual(reader.read(time: 102), [amd, GraphicsUsage(name: "Intel", percent: 25)])
        try write("/sys/class/drm/card0/device/power/runtime_status", "suspended\n")
        XCTAssertEqual(reader.read(time: 104).first, GraphicsUsage(name: "AMD", percent: 0))
    }

    // MARK: the list

    func testScopesAndOrder() {
        let all = [process(3, memory: 5), process(2, memory: 9), process(1, user: 0), process(9, user: 33), process(4, memory: 5)]
        XCTAssertEqual(all.filter { ProcessScope.mine.contains($0, user: 1000) }.map(\.pid), [3, 2, 4])
        XCTAssertEqual(all.filter { ProcessScope.root.contains($0, user: 1000) }.map(\.pid), [1])
        XCTAssertEqual(ProcessColumn.memory.sort(Array(all.prefix(2)) + [all[4]], descending: true).map(\.pid), [2, 3, 4])
        XCTAssertEqual(SizeText.format(1_572_864), "1.5 MB")
    }

    // MARK: ending

    func testEndsOwnProcess() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["60"]
        try child.run()
        let entry = try XCTUnwrap(TaskSampler().sample().processes.first { $0.pid == child.processIdentifier })
        var other = entry
        other.identity.start += 1
        XCTAssertEqual(ProcessEnder.end(other, .end), .gone, "the number belongs to another process now")
        XCTAssertTrue(child.isRunning)
        XCTAssertEqual(ProcessEnder.end(entry, .end), .sent)
        child.waitUntilExit()
        XCTAssertEqual(child.terminationReason, .uncaughtSignal)
    }

    func testRootNeedsPassword() throws {
        try XCTSkipIf(geteuid() == 0)
        guard case .failed = ProcessEnder.end(process(4242, user: 0), .force) else { return XCTFail("ended without a password") }
        XCTAssertEqual(ProcessEnder.end(process(4242, user: 0), .end, sudo: "/usr/bin/true", password: ""), .wrongPassword)
        guard case .failed = ProcessEnder.end(process(1, user: 0), .end, sudo: "/usr/bin/true", password: "x") else {
            return XCTFail("process 1 must stay")
        }
    }

    func testReadsAnswersOfSudo() {
        XCTAssertEqual(ProcessEnder.result(status: 0, output: ""), .sent)
        XCTAssertEqual(ProcessEnder.result(status: 1, output: "Sorry, try again.\nsudo: no password was provided\nsudo: 1 incorrect password attempt\n"),
                       .wrongPassword)
        XCTAssertEqual(ProcessEnder.result(status: 1, output: "ann is not in the sudoers file.\n"), .notAllowed)
        XCTAssertEqual(ProcessEnder.result(status: 1, output: "kill: (99): No such process\n"), .gone)
        XCTAssertEqual(ProcessEnder.result(status: 1, output: "x\nsudo: broken\n"), .failed("sudo: broken"))
    }
}
