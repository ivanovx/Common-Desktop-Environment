// Програмата на екрана за вход и тръбите към нея (RunGreeter, SendRequest,
// GetResponse от dtlogin/session.c).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Защо чакането е прекъснато.
enum Interruption: Error, Equatable {
    /// Екранът е излязъл или е пратил нещо невалидно.
    case closed
    /// SIGTERM: демонът спира дисплея.
    case terminated
    /// SIGHUP: нови настройки.
    case hangup
    /// Отдалеченият X сървър не отговаря.
    case displayLost
}

final class GreeterChannel: LoginPrompter {
    let pid: pid_t
    private let requests: Int32
    private let responses: Int32
    /// Вика се на `checkInterval` секунди, докато се чака; false = X сървърът го няма.
    private let checkInterval: Double?
    private let check: () -> Bool
    private(set) var interruption: Interruption?
    /// Потребителят е натиснал Clear по време на опита.
    private var cleared = false

    init?(argv: [String], environment: ProcessEnvironment, identity: ProcessIdentity?,
          checkInterval: Double? = nil, check: @escaping () -> Bool = { true }, logger: Logger) {
        var down: [Int32] = [-1, -1], up: [Int32] = [-1, -1]
        guard pipe(&down) == 0 else { return nil }
        guard pipe(&up) == 0 else { close(down[0]); close(down[1]); return nil }
        let pid = ProcessLauncher(argv: argv, environment: environment, identity: identity,
                                  input: down[0], output: up[1]).start(logger: logger)
        close(down[0]); close(up[1])
        guard let pid else { close(down[1]); close(up[0]); return nil }
        self.pid = pid
        requests = down[1]
        responses = up[0]
        self.checkInterval = checkInterval
        self.check = check
    }

    deinit { close(requests); close(responses) }

    private func waitReadable() throws {
        while true {
            if SignalPipe.takeTerminate() != nil { throw Interruption.terminated }
            if SignalPipe.takeHangup() { throw Interruption.hangup }
            let start = monotonicSeconds()
            if SignalPipe.wait(for: responses, seconds: checkInterval) { return }
            if let checkInterval, monotonicSeconds() - start >= checkInterval, !check() {
                throw Interruption.displayLost
            }
        }
    }

    /// Праща `request` и чака отговора му.
    func exchange(_ request: GreeterRequest) throws -> GreeterResponse {
        if let interruption { throw interruption }
        do {
            guard GreeterWire.write(GreeterWire.encode(request), to: requests),
                  let packet = try GreeterWire.readPacket(fd: responses, wait: waitReadable),
                  let response = GreeterWire.decodeResponse(packet) else { throw Interruption.closed }
            return response
        } catch {
            interruption = error as? Interruption ?? .closed
            throw error
        }
    }

    /// Въпросът за име, с който започва всеки опит.
    func askLogin() throws -> GreeterResponse {
        cleared = false
        return try exchange(.challenge(echo: true, id: GreeterPrompt.login, text: "Login:", userName: nil))
    }

    // MARK: LoginPrompter

    func ask(_ prompt: String, echo: Bool) -> String? {
        guard !cleared else { return nil }
        let isPassword = !echo && prompt.lowercased().hasPrefix("password")
        guard let response = try? exchange(.challenge(
            echo: echo, id: isPassword ? GreeterPrompt.password : GreeterPrompt.other,
            text: prompt, userName: nil)) else { return nil }
        if case .challenge(let answer) = response { return answer }
        cleared = true
        return nil
    }

    func show(_ message: String) { _ = try? exchange(.message(id: 0, text: message)) }
}
