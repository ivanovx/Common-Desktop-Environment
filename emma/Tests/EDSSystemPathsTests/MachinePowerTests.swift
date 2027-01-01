@testable import EDSSystemPaths
import XCTest

final class MachinePowerTests: XCTestCase {
    func testCodesAndOperationsLeadBack() {
        for power in MachinePower.allCases {
            XCTAssertEqual(MachinePower(sessionExitCode: power.sessionExitCode), power)
            XCTAssertEqual(MachinePower(operation: power.operation), power)
        }
        // What a session that ended or failed gives.
        for code: Int32 in [0, 1, 2, 6, 7, 127, 143] { XCTAssertNil(MachinePower(sessionExitCode: code)) }
        XCTAssertNil(MachinePower(operation: "XSession_Exit"))
    }

    #if os(Linux)
    func testCommands() {
        XCTAssertEqual(MachinePower.shutDown.command { _ in true }, ["/usr/bin/systemctl", "poweroff"])
        XCTAssertEqual(MachinePower.restart.command { !$0.contains("system/") && $0 != "/run/systemd/system" }, ["/usr/bin/loginctl", "reboot"])
        XCTAssertEqual(MachinePower.shutDown.command { _ in false }, ["/sbin/shutdown", "-h", "now"])
    }
    #endif
}
