import XCTest
@testable import DtPrintCore

/// Output of CUPS in the C locale.
enum Fixture {
    static let devices = """
        device for Office: ipp://printserver.local:631/printers/office
        device for HP_LaserJet: usb://HP/LaserJet%20P1102?serial=000
        device for PDF: cups-pdf:/

        """
    static let accepting = """
        HP_LaserJet accepting requests since Tue Dec 24 21:00:00 2026
        Office not accepting requests since Tue Dec 24 20:00:00 2026 -
        \tRejecting Jobs
        PDF accepting requests since Tue Dec 24 21:00:00 2026

        """
    static let printing = """
        printer HP_LaserJet now printing HP_LaserJet-12.  enabled since Tue Dec 24 21:00:00 2026
        printer Office is idle.  enabled since Tue Dec 24 20:00:00 2026
        printer PDF disabled since Tue Dec 24 21:00:00 2026 -
        \tPaused

        """
    static let lpq = """
        HP_LaserJet is ready and printing
        Rank    Owner   Job     File(s)                         Total Size
        active  ivan    12      report final.pdf                123456 bytes
        1st     root    13      (stdin)                         1024 bytes

        """
    static let lpstatO = """
        HP_LaserJet-12          ivan            123456   Tue Dec 24 22:00:01 2026
        HP_LaserJet-13          root              1024   Tue Dec 24 22:05:30 2026

        """
}

final class OutputTests: XCTestCase {
    func testPrinters() {
        let printers = PrintOutput.printers(Fixture.devices)
        XCTAssertEqual(printers.map(\.name), ["HP_LaserJet", "Office", "PDF"])
        XCTAssertEqual(printers[1].deviceText, "office on printserver.local")
        XCTAssertNil(printers[0].remote)
        XCTAssertEqual(printers[0].deviceText, "usb://HP/LaserJet%20P1102?serial=000")
        XCTAssertEqual(PrintOutput.notAccepting(Fixture.accepting), ["Office"])
        XCTAssertEqual(PrintOutput.disabled(Fixture.printing), ["PDF"])
        XCTAssertEqual(PrintOutput.defaultPrinter("system default destination: PDF\n"), "PDF")
        XCTAssertNil(PrintOutput.defaultPrinter("no system default destination\n"))
    }

    func testJobs() {
        let jobs = PrintOutput.jobs(lpq: Fixture.lpq, lpstat: Fixture.lpstatO, printer: "HP_LaserJet")
        XCTAssertEqual(jobs.count, 2)
        XCTAssertEqual(jobs[0].name, "report final.pdf")
        XCTAssertEqual(jobs[0].number, "12")
        XCTAssertEqual(jobs[0].owner, "ivan")
        XCTAssertEqual(jobs[0].position, 1)
        XCTAssertEqual(jobs[0].size, "123456")
        XCTAssertEqual(jobs[0].date, "Dec 24")
        XCTAssertEqual(jobs[0].time, "22:00:01")
        XCTAssertEqual(jobs[1].name, "(stdin)")
        XCTAssertEqual(jobs[1].position, 2)
        XCTAssertEqual(jobs[1].cancelCommand, ["cancel", "HP_LaserJet-13"])
        XCTAssertEqual(PrintOutput.jobs("HP_LaserJet is ready\nno entries\n", printer: "HP_LaserJet"), [])
    }

    /// LPRng prints a priority column and the computer of the owner.
    func testJobsWithPriority() {
        let text = "Printer: lp@host\nRank Pri Owner Job Files Total Size\n1st 0  mgreess@host    7   ParseJobs.C   33367 bytes\n"
        let jobs = PrintOutput.jobs(text, printer: "lp")
        XCTAssertEqual(jobs.first?.owner, "mgreess@host")
        XCTAssertEqual(jobs.first?.user, "mgreess")
        XCTAssertEqual(jobs.first?.name, "ParseJobs.C")
        XCTAssertEqual(jobs.first?.position, 2)
    }

    func testOtherDateOrder() {
        let times = PrintOutput.times("PDF-3  ivan  10  Tue 24 Dec 2026 10:00:00 PM EET\n")
        XCTAssertEqual(times["3"]?.date, "Dec 24")
        XCTAssertEqual(times["3"]?.time, "10:00:00")
    }

    func testSystem() {
        let system = PrintSystem { arguments in
            switch arguments.joined(separator: " ") {
            case "lpstat -v": (0, Fixture.devices)
            case "lpstat -a": (0, Fixture.accepting)
            case "lpstat -p": (0, Fixture.printing)
            case "lpq -P HP_LaserJet": (0, Fixture.lpq)
            case "lpstat -o HP_LaserJet": (0, Fixture.lpstatO)
            case "cancel HP_LaserJet-12": (0, "")
            default: (1, "cancel: unknown job")
            }
        }
        let printers = system.printers()
        XCTAssertEqual(printers.filter(\.hasProblem).map(\.name), ["Office", "PDF"])
        XCTAssertEqual(printers[1].statusText, ["The Office printer queue is out of service."])
        let jobs = system.jobs(of: "HP_LaserJet")
        XCTAssertNil(system.cancel(jobs[0]))
        XCTAssertEqual(system.cancel(jobs[1]), "cancel: unknown job")
    }

    func testChoice() {
        XCTAssertEqual(PrinterChoice.choose(arguments: ["-all"], environment: [:], systemDefault: nil), .all)
        XCTAssertEqual(PrinterChoice.choose(arguments: ["-p", "Office"], environment: ["LPDEST": "PDF"], systemDefault: nil), .one("Office"))
        XCTAssertEqual(PrinterChoice.choose(arguments: [], environment: ["LPDEST": "PDF"], systemDefault: "X"), .one("PDF"))
        XCTAssertEqual(PrinterChoice.choose(arguments: [], environment: [:], systemDefault: "X"), .one("X"))
        XCTAssertNil(PrinterChoice.choose(arguments: [], environment: [:], systemDefault: nil))
    }
}

final class SettingsTests: XCTestCase {
    func testSessionRoundTrip() {
        var settings = PrintSettings()
        settings.representation = .details
        settings.onlyMine = true
        settings.interval = 45
        settings.hidden = ["PDF"]
        settings.open = ["Office"]
        let text = settings.sessionText
        XCTAssertTrue(text.contains("*Representation: Details\n"))
        var values: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.dropFirst().split(separator: ":", maxSplits: 1)
            values[String(parts[0])] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        XCTAssertEqual(PrintSettings(resource: { values[$0] }, printers: ["Office", "PDF", "HP"]), settings)
    }

    func testIntervalIsKeptInRange() {
        XCTAssertEqual(PrintSettings(resource: { $0 == "UpdateInterval" ? "0" : nil }).interval, 1)
    }
}

final class ActionTests: XCTestCase {
    func testPrinterAction() {
        let action = PrinterAction(queue: "Office")
        let text = action.text()
        XCTAssertTrue(text.contains("ACTION Office_Print\n{\n        ARG_TYPE                *\n        LABEL                   Office\n"))
        XCTAssertTrue(text.contains("EXEC_STRING             env LPDEST=Office \\\n"))
        XCTAssertTrue(text.contains("DESCRIPTION             This is the Office printer queue.\n"))
        XCTAssertTrue(text.contains("EXEC_STRING             dtaction Dtprintinfo Office\n"))
        var changed = action
        changed.label = "Second floor"
        changed.icon = "Dtprtr"
        XCTAssertEqual(PrinterAction(queue: "Office", text: changed.text()), changed)
        XCTAssertEqual(PrinterAction.systemPath(configuration: "/etc/dt", language: nil, queue: "Office"), "/etc/dt/appconfig/types/C/Office.dt")
    }
}

final class ViewTests: XCTestCase {
    let jobs = PrintOutput.jobs(lpq: Fixture.lpq, lpstat: Fixture.lpstatO, printer: "HP_LaserJet")

    func testOnePrinter() {
        var view = PrintView(printers: [Printer(name: "HP_LaserJet")], jobs: ["HP_LaserJet": jobs], user: "ivan")
        XCTAssertEqual(view.rows.count, 3)
        XCTAssertEqual(view.statusLine, "2 Jobs")
        view.settings.onlyMine = true
        XCTAssertEqual(view.rows.count, 2)
        XCTAssertEqual(view.statusLine, "Showing only my jobs: 1 Jobs")
        view.user = "nobody"
        XCTAssertEqual(view.rows.last, .empty(printer: "HP_LaserJet"))
    }

    func testPrintManager() {
        let printers = PrintOutput.printers(Fixture.devices)
        var view = PrintView(printers: printers, jobs: ["HP_LaserJet": jobs], showsAll: true, user: "ivan")
        XCTAssertEqual(view.rows.map { row in if case .printer(let printer, _) = row { printer.name } else { "" } },
                       ["HP_LaserJet", "Office", "PDF"])
        view.settings.open = ["HP_LaserJet"]
        view.settings.hidden = ["PDF"]
        XCTAssertEqual(view.rows.count, 4)
        XCTAssertEqual(view.statusLine, "3 Printers 1 Hidden")
        XCTAssertEqual(view.find("REPORT", ignoreCase: true, exact: false, onlyMine: false).map(\.number), ["12"])
        XCTAssertEqual(view.find("REPORT", ignoreCase: false, exact: false, onlyMine: false), [])
        XCTAssertEqual(view.find("(stdin)", ignoreCase: false, exact: true, onlyMine: true), [])
        XCTAssertEqual(view.find("", ignoreCase: false, exact: false, onlyMine: false).count, 2)
    }
}
