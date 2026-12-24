import XCTest
@testable import DtPdmCore

final class SetupTests: XCTestCase {
    func testSavedOptions() {
        let setup = PrintSetup(printer: "Office", saved: "copies=2 device-uri=ipp://x/printers/office job-sheets=none,none "
                               + "orientation-requested=4 sides=two-sided-short-edge PageSize=A4 printer-info='Second floor'")
        XCTAssertEqual(setup.copies, 2)
        XCTAssertEqual(setup.orientation, .landscape)
        XCTAssertEqual(setup.plex, .tumble)
        XCTAssertEqual(setup.pageSize, "A4")
        XCTAssertFalse(setup.banner)
        XCTAssertEqual(PrintSetup.values("a='b c' d=e")["a"], "b c")
    }

    func testCommands() {
        var setup = PrintSetup(printer: "Office")
        setup.copies = 3
        setup.plex = .duplex
        setup.pageSize = "Letter"
        XCTAssertEqual(setup.lpoptionsCommand, ["lpoptions", "-p", "Office", "-o", "copies=3", "-o", "orientation-requested=3",
                                                "-o", "sides=two-sided-long-edge", "-o", "job-sheets=none", "-o", "PageSize=Letter"])
        XCTAssertEqual(setup.lpCommand(["/tmp/a b.txt"]), ["lp", "-d", "Office", "-n", "3", "-o", "orientation-requested=3",
                                                           "-o", "sides=two-sided-long-edge", "-o", "job-sheets=none",
                                                           "-o", "PageSize=Letter", "--", "/tmp/a b.txt"])
        XCTAssertEqual(PrintSetup(printer: "Office", saved: setup.lpoptionsCommand.filter { $0.contains("=") }.joined(separator: " ")), setup)
    }

    func testPrinterOptions() {
        let options = PrinterOption.parse("PageSize/Media Size: Letter *A4 Legal\nInputSlot/Media Source: *Auto Tray1 Manual\nDuplex: None *DuplexNoTumble\n")
        XCTAssertEqual(options.map(\.key), ["PageSize", "InputSlot", "Duplex"])
        XCTAssertEqual(options[0].label, "Media Size")
        XCTAssertEqual(options[0].choices, ["Letter", "A4", "Legal"])
        XCTAssertEqual(options[0].current, "A4")
        XCTAssertEqual(options[2].label, "Duplex")
    }
}
