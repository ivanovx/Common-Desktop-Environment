import DtControlCore
import Foundation
import XCTest

final class SystemInfoTests: XCTestCase {
    func testPages() {
        XCTAssertEqual(ControlPage(name: "keyboard"), .keyboard)
        XCTAssertEqual(ControlPage(name: "Date & Time"), .datetime)
        XCTAssertEqual(ControlPage(name: "ABOUT"), .about)
        XCTAssertNil(ControlPage(name: "nothing"))
    }

    func testOsRelease() {
        let values = SystemInfo.keyValues("NAME=\"Debian GNU/Linux\"\nPRETTY_NAME='Debian 13'\nID=debian\n")
        XCTAssertEqual(values["NAME"], "Debian GNU/Linux")
        XCTAssertEqual(values["PRETTY_NAME"], "Debian 13")
        XCTAssertEqual(values["ID"], "debian")
    }

    func testFakeSystem() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sysinfo-\(getpid())").path
        defer { try? FileManager.default.removeItem(atPath: root) }
        for dir in ["/etc", "/proc"] {
            try FileManager.default.createDirectory(atPath: root + dir, withIntermediateDirectories: true)
        }
        try "PRETTY_NAME=\"Test OS 1\"\n".write(toFile: root + "/etc/os-release", atomically: true, encoding: .utf8)
        try "processor\t: 0\nmodel name\t: Test   CPU\nprocessor\t: 1\nmodel name\t: Test CPU\n"
            .write(toFile: root + "/proc/cpuinfo", atomically: true, encoding: .utf8)
        try "MemTotal:       16777216 kB\n".write(toFile: root + "/proc/meminfo", atomically: true, encoding: .utf8)
        try "90061.5 1000.0\n".write(toFile: root + "/proc/uptime", atomically: true, encoding: .utf8)
        let info = SystemInfo(root: root)
        XCTAssertEqual(info.operatingSystem, "Test OS 1")
        XCTAssertEqual(info.processor, "Test CPU × 2")
        XCTAssertEqual(info.memory, "16.0 GiB")
        XCTAssertEqual(info.uptime, "1 day, 1 hour")
        XCTAssertTrue(info.system.contains { $0.name == "Kernel" })
    }

    func testDesktopAndLibraries() {
        let desktop = SystemInfo().desktop
        XCTAssertEqual(desktop.first { $0.name == "Version" }?.value, "0.0.185")
        XCTAssertTrue(desktop.contains { $0.name == "Written in" && $0.value.hasPrefix("Swift 6") })
        XCTAssertEqual(LibraryProbe.dotted(21400), "2.14.0")
        let libraries = SystemInfo().libraries
        XCTAssertEqual(libraries.count, LibraryProbe.all.count)
        // The test runs with the C library loaded at least.
        XCTAssertNotEqual(libraries.first { $0.name == "C library" }?.value, "not installed")
    }
}
