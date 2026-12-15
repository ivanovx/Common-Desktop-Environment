import Dispatch
import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

struct SessionOptions {
    var windowManager: String?
    var panel: String?
    var display: String?
    var dryRun = false
    var help = false
}

enum SessionError: Error, CustomStringConvertible {
    case usage(String)
    case missingExecutable(String)

    var description: String {
        switch self {
        case .usage(let message): return message
        case .missingExecutable(let path): return "executable not found or not executable: \(path)"
        }
    }
}

func resourceValue(_ name: String, in files: [URL]) -> String? {
    for file in files {
        guard let contents = try? String(contentsOf: file, encoding: .utf8) else { continue }
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("!") else { continue }
            let pair = line.split(maxSplits: 1, whereSeparator: { $0 == ":" || $0 == "=" })
            guard pair.count == 2,
                  pair[0].trimmingCharacters(in: .whitespaces) == name else { continue }
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
    }
    return nil
}

func configFiles() -> [URL] {
    let home = FileManager.default.homeDirectoryForCurrentUser
    var files = [home.appendingPathComponent(".Xresources"), home.appendingPathComponent(".Xdefaults")]
    if let xauthority = ProcessInfo.processInfo.environment["XENVIRONMENT"] {
        files.insert(URL(fileURLWithPath: xauthority), at: 0)
    }
    return files
}

func parseArguments(_ args: [String]) throws -> SessionOptions {
    var result = SessionOptions()
    var index = 0
    while index < args.count {
        let option = args[index]
        index += 1
        switch option {
        case "--help", "-h": result.help = true
        case "--dry-run": result.dryRun = true
        case "--wm", "--panel", "--display":
            guard index < args.count else { throw SessionError.usage("\(option) requires a value") }
            let value = args[index]
            index += 1
            switch option {
            case "--wm": result.windowManager = value
            case "--panel": result.panel = value
            default: result.display = value
            }
        default: throw SessionError.usage("unknown option: \(option)")
        }
    }
    return result
}

func splitCommand(_ command: String) -> [String] {
    // Resource commands in CDE are conventionally whitespace-separated. Preserve quoted
    // arguments so paths and arguments with spaces remain usable without invoking a shell.
    var words: [String] = []
    var current = ""
    var quote: Character?
    var escaped = false
    for character in command {
        if escaped { current.append(character); escaped = false; continue }
        if character == "\\" { escaped = true; continue }
        if let activeQuote = quote {
            if character == activeQuote { quote = nil } else { current.append(character) }
        } else if character == "\"" || character == "'" {
            quote = character
        } else if character.isWhitespace {
            if !current.isEmpty { words.append(current); current = "" }
        } else {
            current.append(character)
        }
    }
    if escaped { current.append("\\") }
    if !current.isEmpty { words.append(current) }
    return words
}

func executablePath(_ command: String) -> String? {
    if command.contains("/") { return FileManager.default.isExecutableFile(atPath: command) ? command : nil }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
    for directory in path.split(separator: ":") {
        let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent(command).path
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return nil
}

final class SessionSupervisor {
    private var children: [(name: String, process: Process)] = []
    private var signalSources: [DispatchSourceSignal] = []
    private let exitLock = NSLock()
    private var isStopping = false

    func run(windowManager: [String], panel: [String]?) throws -> Int32 {
        if let display = ProcessInfo.processInfo.environment["DISPLAY"], !display.isEmpty {
            print("dtsession-swift: display \(display)")
        }
        try launch(name: "window manager", command: windowManager)
        if let panel { try launch(name: "panel", command: panel) }

        for signalNumber in [SIGINT, SIGTERM, SIGHUP] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
            source.setEventHandler { [weak self] in self?.stopAll() }
            source.resume()
            signalSources.append(source)
        }

        let group = DispatchGroup()
        for child in children {
            group.enter()
            child.process.terminationHandler = { [weak self] process in
                print("dtsession-swift: \(child.name) exited (\(process.terminationStatus))")
                self?.stopAll()
                group.leave()
            }
        }
        group.wait()
        return children.first(where: { $0.name == "window manager" })?.process.terminationStatus ?? 0
    }

    private func launch(name: String, command: [String]) throws {
        guard let executable = command.first, let resolved = executablePath(executable) else {
            throw SessionError.missingExecutable(command.first ?? "")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: resolved)
        process.arguments = Array(command.dropFirst())
        process.environment = ProcessInfo.processInfo.environment
        do {
            try process.run()
            children.append((name, process))
            print("dtsession-swift: started \(name): \(([resolved] + process.arguments).joined(separator: " "))")
        } catch {
            throw SessionError.missingExecutable("\(resolved): \(error)")
        }
    }

    private func stopAll() {
        exitLock.lock()
        guard !isStopping else { exitLock.unlock(); return }
        isStopping = true
        exitLock.unlock()
        for child in children where child.process.isRunning { child.process.terminate() }
    }
}

let usage = """
dtsession-swift — Swift session process supervisor (CDE)

Usage: dtsession-swift [--wm COMMAND] [--panel COMMAND] [--display NAME] [--dry-run]

Reads Dtsession*wmStartupCommand and Dtsession*panelStartupCommand from
$XENVIRONMENT, ~/.Xresources, then ~/.Xdefaults. Defaults to mwm from PATH.
Commands are launched directly (without a shell).
"""

do {
    var options = try parseArguments(Array(CommandLine.arguments.dropFirst()))
    if options.help { print(usage); exit(0) }
    if let display = options.display { setenv("DISPLAY", display, 1) }

    let resources = configFiles()
    if options.windowManager == nil {
        options.windowManager = resourceValue("Dtsession*wmStartupCommand", in: resources)
            ?? resourceValue("Dtsession.wmStartupCommand", in: resources)
            ?? "mwm"
    }
    if options.panel == nil {
        options.panel = resourceValue("Dtsession*panelStartupCommand", in: resources)
            ?? resourceValue("Dtsession.panelStartupCommand", in: resources)
    }

    let wm = splitCommand(options.windowManager ?? "mwm")
    let panel = options.panel.map(splitCommand)
    guard !wm.isEmpty, panel?.isEmpty != true else { throw SessionError.usage("empty startup command") }

    if options.dryRun {
        print("window manager: \(wm.joined(separator: " "))")
        if let panel { print("panel: \(panel.joined(separator: " "))") }
        else { print("panel: not configured") }
        print("resources: \(resources.map(\.path).joined(separator: ", "))")
        exit(0)
    }
    exit(try SessionSupervisor().run(windowManager: wm, panel: panel))
} catch {
    FileHandle.standardError.write(Data("dtsession-swift: \(error)\n\(usage)\n".utf8))
    exit(2)
}
