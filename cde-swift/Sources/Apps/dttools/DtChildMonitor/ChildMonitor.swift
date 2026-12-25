// dtexec stands between the desktop and the command of an action
// (programs/dtexec/Main.c): it tells the desktop when the command ends,
// writes its errors to the log and keeps its terminal open.

import DtSvcCore
import Foundation

public final class ChildMonitor: @unchecked Sendable {
    private enum Phase { case running, reporting, lingering }

    /// A caller that does not answer is not waited for longer than this.
    private static let answerTime = 300.0
    /// After a SIGTERM the command has this long to end by itself.
    private static let terminationTime = 5.0

    private let options: MonitorOptions
    private let environment: Environment
    private let log: MessageLog
    private let queue = DispatchQueue.main

    private var phase = Phase.running
    private var lingering: Lingering
    private var started = Date()
    private var link: CallerLink?
    private var signals: [DispatchSourceSignal] = []
    private var errorPipe: FileHandle?
    private var errors: DispatchSourceRead?
    private var pendingErrors: [UInt8] = []
    private var flush: DispatchWorkItem?

    public init(options: MonitorOptions, program: String, environment: Environment = ProcessInfo.processInfo.environment) {
        self.options = options
        self.environment = environment
        lingering = options.lingering
        log = MessageLog(program: "(\(program)) \(options.command.first ?? "")", environment: environment)
    }

    /// Everything else happens on the main queue, and ends the program.
    public func start() {
        catchSignals()
        started = Date()
        if options.command.isEmpty { queue.async { self.ended() } } else { launch() }
        guard let caller = options.caller else { return }
        do {
            link = try CallerLink(caller, queue: queue)
            link?.onLost = { [weak self] in self?.callerIsGone() }
        } catch {
            MessageLog(program: "Dtexec", environment: environment)
                .log(.standardError, "Could not connect to ToolTalk:\n\(error)\n")
        }
    }

    // MARK: - signals

    private func on(_ number: Int32, _ handler: @escaping () -> Void) {
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
        source.setEventHandler(handler: handler)
        source.resume()
        signals.append(source)
    }

    /// They are for the command, which has them too when it is in our
    /// process group. Here they say that nobody wants the terminal.
    private func catchSignals() {
        for number in [SIGUSR1, SIGUSR2, SIGHUP] { on(number) { [self] in stopLingering() } }
        on(SIGTERM) { [self] in
            stopLingering()
            guard phase == .running else { return }
            queue.asyncAfter(deadline: .now() + Self.terminationTime) { [self] in if phase == .running { abandon() } }
        }
        on(SIGINT) { [self] in abandon() }
    }

    private func stopLingering() {
        lingering = .none
        if phase == .lingering { _exit(0) }
    }

    /// Leaves the command to itself.
    private func abandon() {
        if let link { link.finish(.failed) } else { removeFiles() }
        flushErrors()
        _exit(0)
    }

    // MARK: - the command

    private func launch() {
        var attributes = posix_spawnattr_t(), actions = posix_spawn_file_actions_t()
        posix_spawnattr_init(&attributes)
        posix_spawn_file_actions_init(&actions)
        defer {
            posix_spawnattr_destroy(&attributes)
            posix_spawn_file_actions_destroy(&actions)
        }
        var all = sigset_t()
        sigfillset(&all)
        posix_spawnattr_setsigdefault(&attributes, &all)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF))

        // Without a terminal its errors would be lost.
        var ends: [Int32] = [-1, -1]
        if lingering == .none, pipe(&ends) == 0 {
            ends.forEach { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }
            posix_spawn_file_actions_adddup2(&actions, ends[1], STDERR_FILENO)
            watchErrors(ends[0])
        }
        let words: [UnsafeMutablePointer<CChar>?] = options.command.map { strdup($0) } + [nil]
        let variables: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (words + variables).forEach { free($0) } }
        var pid: pid_t = 0
        let status = posix_spawnp(&pid, options.command[0], &actions, &attributes, words, variables)
        if status != 0 {
            let text = Data("Cannot execute \"\(options.command[0])\".\n".utf8)
            (ends[1] >= 0 ? FileHandle(fileDescriptor: ends[1]) : .standardError).write(text)
        }
        if ends[1] >= 0 { close(ends[1]) }
        guard status == 0 else { return queue.async { self.ended() } }
        let child = pid
        Thread.detachNewThread { [self] in
            var status: Int32 = 0
            while waitpid(child, &status, 0) < 0, errno == EINTR {}
            queue.async { self.ended() }
        }
    }

    private func ended() {
        guard phase == .running else { return }
        phase = .reporting
        guard let link else { return callerIsGone() }
        link.finish(.done) { [weak self] in self?.linger() }
        queue.asyncAfter(deadline: .now() + Self.answerTime) { [weak self] in self?.callerIsGone() }
    }

    /// Nobody else will remove the temporary files.
    private func callerIsGone() {
        link?.close()
        link = nil
        guard phase == .reporting else { return }
        removeFiles()
        linger()
    }

    private func removeFiles() {
        for file in options.temporaryFiles {
            chmod(file, 0o600)
            unlink(file)
        }
    }

    private func linger() {
        guard phase == .reporting else { return }
        phase = .lingering
        link?.close()
        link = nil
        if errors != nil { readErrors() }
        flushErrors()
        switch lingering {
        case .forever: break
        case .none: _exit(0)
        case .ifShorter(let seconds): if Date().timeIntervalSince(started) >= Double(seconds) { _exit(0) }
        }
    }

    // MARK: - its errors

    private func watchErrors(_ descriptor: Int32) {
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        errorPipe = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [weak self] in self?.readErrors() }
        errors = source
        source.resume()
    }

    private func readErrors() {
        guard let descriptor = errorPipe?.fileDescriptor else { return }
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            if count == 0 {
                errors?.cancel()
                errors = nil
            }
            guard count > 0 else { break }
            pendingErrors += buffer[..<count]
            if pendingErrors.count >= 65535 { flushErrors() }
        }
        // What is written together goes into one entry of the log.
        flush?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushErrors() }
        flush = work
        queue.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func flushErrors() {
        guard !pendingErrors.isEmpty else { return }
        log.log(.standardError, String(decoding: pendingErrors, as: UTF8.self))
        pendingErrors = []
    }
}
