import Foundation

/// The print commands of the system (lpstat, lpq, cancel), run in the C
/// locale. `run` can be replaced, for tests.
public struct PrintSystem: Sendable {
    public typealias Runner = @Sendable ([String]) -> (status: Int32, output: String)
    public var run: Runner

    public init(run: @escaping Runner = PrintSystem.shell) { self.run = run }

    /// Runs a program found in PATH and collects what it prints (Invoke.C).
    public static let shell: Runner = { arguments in
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["LANG"] = "C"
        environment["LC_ALL"] = "C"
        process.environment = environment
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return (127, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// The queues with their state (`PrintSubSystem::InitChildren`, `DtPrinterIcon::Update`).
    public func printers() -> [Printer] {
        let notAccepting = PrintOutput.notAccepting(run(["lpstat", "-a"]).output)
        let disabled = PrintOutput.disabled(run(["lpstat", "-p"]).output)
        return PrintOutput.printers(run(["lpstat", "-v"]).output).map { printer in
            var printer = printer
            printer.isAccepting = !notAccepting.contains(printer.name)
            printer.isEnabled = !disabled.contains(printer.name)
            return printer
        }
    }

    public func defaultPrinter() -> String? { PrintOutput.defaultPrinter(run(["lpstat", "-d"]).output) }

    /// `LocalPrintJobs`.
    public func jobs(of printer: String) -> [PrintJob] {
        PrintOutput.jobs(lpq: run(["lpq", "-P", printer]).output, lpstat: run(["lpstat", "-o", printer]).output, printer: printer)
    }

    /// Nil when the job is gone; else what the command said.
    public func cancel(_ job: PrintJob) -> String? {
        let result = run(job.cancelCommand)
        return result.status == 0 ? nil : result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
