// dtperf: starts the desktop on a display of its own, leaves it alone and
// writes down the memory, the CPU time and the wakeups of every program, so
// a change that makes one of them heavier is seen.

import DtPerfCore
import Foundation

let usage = """
Usage: dtperf [--bin=DIR] [--seconds=N] [--settle=N] [--save=FILE]
              [--compare=FILE [--tolerance=PERCENT]] [PROGRAM ...]
       dtperf --attach [--seconds=N] [...] PROGRAM ...
Starts Xvfb, a message bus, dtwm and the programs with an empty home
directory, waits --settle seconds (5) and measures for --seconds (10).
--attach measures the programs of this user that run already.
--save writes the result as JSON; --compare tells what is worse than in such
a file and ends with 1 then (more than 15% by default).
"""

struct Options {
    var bin = "/usr/dt/bin"
    var seconds = 10.0, settle = 5.0, tolerance = 15.0
    var save: String?, compare: String?
    var attaches = false
    var programs: [String] = []
}

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("dtperf: \(text)\n".utf8))
    exit(2)
}

var options = Options()
for argument in CommandLine.arguments.dropFirst() {
    let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
    let value = parts.count > 1 ? parts[1] : ""
    func number() -> Double {
        guard let number = Double(value), number > 0 else { fail("\(argument): not a number") }
        return number
    }
    switch parts[0] {
    case "--help", "-h": print(usage); exit(0)
    case "--bin": options.bin = value
    case "--seconds": options.seconds = number()
    case "--settle": options.settle = number()
    case "--tolerance": options.tolerance = number()
    case "--save": options.save = value
    case "--compare": options.compare = value
    case "--attach": options.attaches = true
    default:
        guard !argument.hasPrefix("-") else { fail("\(argument): unknown option\n\(usage)") }
        options.programs.append(argument)
    }
}

/// The programs this one started, stopped at the end whatever happens.
var started: [Process] = []
var home: URL?

func cleanUp() {
    for process in started.reversed() where process.isRunning { process.terminate() }
    if let home { try? FileManager.default.removeItem(at: home) }
}

func start(_ path: String, _ arguments: [String], _ environment: [String: String], output: Any? = nil) -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output ?? FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch {
        cleanUp()
        fail("cannot start \(path): \(error.localizedDescription)")
    }
    started.append(process)
    return process
}

func find(_ name: String) -> String? {
    (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin").split(separator: ":")
        .map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
}

/// The first line a program prints: the display or the address.
func firstLine(_ pipe: Pipe) -> String {
    var bytes: [UInt8] = []
    while let byte = try? pipe.fileHandleForReading.read(upToCount: 1)?.first, byte != 0x0A { bytes.append(byte) }
    return String(decoding: bytes, as: UTF8.self)
}

/// Starts everything; the names and process ids to measure.
func startDesktop(_ programs: [String]) -> [(String, Int32)] {
    guard let server = find("Xvfb") else { fail("Xvfb is not installed") }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("dtperf-\(getpid())")
    do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    catch { fail("\(directory.path): \(error.localizedDescription)") }
    home = directory
    var environment = ProcessInfo.processInfo.environment
    for name in ["WAYLAND_DISPLAY", "SESSION_MANAGER", "DBUS_SESSION_BUS_ADDRESS", "XAUTHORITY", "DISPLAY"] { environment[name] = nil }
    environment["HOME"] = directory.path
    environment["XDG_RUNTIME_DIR"] = directory.path
    environment["PATH"] = options.bin + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
    // The server picks a free display and writes its number.
    let display = Pipe()
    _ = start(server, ["-displayfd", "1", "-screen", "0", "1280x1024x24", "-nolisten", "tcp"], environment, output: display)
    let number = firstLine(display)
    guard !number.isEmpty else { cleanUp(); fail("Xvfb did not start") }
    environment["DISPLAY"] = ":" + number
    if let daemon = find("dbus-daemon") {
        let address = Pipe()
        _ = start(daemon, ["--session", "--nofork", "--print-address"], environment, output: address)
        environment["DBUS_SESSION_BUS_ADDRESS"] = firstLine(address)
    }
    return programs.map { name in
        let process = start(name.contains("/") ? name : options.bin + "/" + name, [], environment)
        Thread.sleep(forTimeInterval: name == "dtwm" ? 1 : 0.3)
        return ((name as NSString).lastPathComponent, process.processIdentifier)
    }
}

/// The processes of this user called one of `names`.
func running(_ names: [String]) -> [(String, Int32)] {
    let process = Process(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: find("ps") ?? "/bin/ps")
    process.arguments = ["-U", String(getuid()), "-o", "pid=", "-o", "comm="]
    process.standardOutput = output
    guard (try? process.run()) != nil else { fail("cannot run ps") }
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return text.split(separator: "\n").compactMap { line in
        let words = line.split(separator: " ", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard words.count == 2, let pid = Int32(words[0]), names.contains(words[1]) else { return nil }
        return (words[1], pid)
    }
}

let targets: [(String, Int32)]
if options.attaches {
    guard !options.programs.isEmpty else { fail("--attach needs the names of the programs") }
    targets = running(options.programs)
    guard !targets.isEmpty else { fail("none of them runs") }
} else {
    signal(SIGINT) { _ in cleanUp(); _exit(130) }
    targets = startDesktop(options.programs.isEmpty ? ["dtwm", "dtterm", "dtpad", "dtfile", "dtstyle", "dtcalc"] : options.programs)
    Thread.sleep(forTimeInterval: options.settle)
}

let before = targets.map { ProcessSample.take($0.1) }
Thread.sleep(forTimeInterval: options.seconds)
var programs: [ProgramUsage] = [], isComplete = true
for ((name, pid), start) in zip(targets, before) {
    guard let start, let end = ProcessSample.take(pid), end.rss > 0 else {
        print("\(name): ended by itself")
        isComplete = false
        continue
    }
    programs.append(ProgramUsage(name: name, from: start, to: end, seconds: options.seconds))
}
cleanUp()

let report = PerfReport(programs: programs)
print(report.table)
if let path = options.save {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do { try encoder.encode(report).write(to: URL(fileURLWithPath: path)) } catch { fail("\(path): \(error.localizedDescription)") }
}
if let path = options.compare {
    guard let data = FileManager.default.contents(atPath: path),
          let base = try? JSONDecoder().decode(PerfReport.self, from: data) else { fail("\(path): not a measurement") }
    let worse = report.regressions(from: base, tolerance: options.tolerance)
    print(worse.isEmpty ? "Nothing is worse than in \(path)." : "Worse than in \(path):\n  " + worse.joined(separator: "\n  "))
    if !worse.isEmpty { exit(1) }
}
exit(isComplete ? 0 : 1)
