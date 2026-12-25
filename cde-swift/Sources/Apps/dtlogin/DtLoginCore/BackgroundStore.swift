// Тапетът на работния плот като фон на екрана за вход.
//
// Екранът за вход е от името на потребител без права и не вижда домашните
// директории. Затова тапетът на влезлия потребител се чете с неговите собствени
// права (`dtgreet -export-background` го пише на stdout), а root само записва
// байтовете, без да ги тълкува, в директорията на екрана. Картината се декодира
// чак от екрана.
//
// Потокът: ред "режим цвят" (напр. "fill #3A6EA5") и след него файлът на
// картината (нищо = само цвят).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Първият ред на потока.
public struct BackgroundSettings: Equatable {
    public var mode: String
    /// 0xRRGGBB
    public var color: UInt32

    public init(mode: String, color: UInt32) { self.mode = mode; self.color = color }

    public init?(_ line: String) {
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\n" })
        guard parts.count == 2, parts[0].allSatisfy({ $0.isASCII && $0.isLetter }),
              parts[1].count == 7, parts[1].first == "#", let color = UInt32(parts[1].dropFirst(), radix: 16)
        else { return nil }
        self.init(mode: String(parts[0]), color: color)
    }

    public var line: String {
        let hex = String(color & 0xFFFFFF, radix: 16, uppercase: true)
        return "\(mode) #" + String(repeating: "0", count: 6 - hex.count) + hex + "\n"
    }
}

/// Директорията на екрана за вход (`<authDir>/greeter`).
public struct BackgroundStore {
    public static let exportOption = "-export-background"
    public static let imageName = "background"
    public static let settingsName = "background.conf"
    static let maxBytes = 64 << 20

    public let directory: String
    private let logger: Logger

    public init(directory: String, logger: Logger = .shared) {
        self.directory = directory
        self.logger = logger
    }

    /// Екранът може да чете своите файлове тук, но не и да пише.
    func prepare() -> Bool {
        if mkdir(directory, 0o755) != 0 && errno != EEXIST {
            logger.error("Cannot create \(directory): \(String(cString: strerror(errno)))\n")
            return false
        }
        var st = stat()
        guard lstat(directory, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == geteuid() else {
            logger.error("\(directory) is not a directory owned by the login manager\n")
            return false
        }
        return chmod(directory, 0o755) == 0
    }

    /// Записва файл, който само `owner` може да чете.
    func write(_ bytes: [UInt8], as name: String, owner: ProcessIdentity?) -> Bool {
        guard let temporary = makeTemporaryFile(template: directory + "/.newXXXXXX") else { return false }
        let fd = open(temporary, O_WRONLY | O_NOFOLLOW | O_CLOEXEC)
        var ok = fd >= 0 && writeBytes(fd: fd, bytes)
        if ok, let owner, geteuid() == 0 { ok = fchown(fd, owner.uid, owner.gid) == 0 }
        if fd >= 0 { close(fd) }
        ok = ok && rename(temporary, directory + "/" + name) == 0
        if !ok { unlink(temporary) }
        return ok
    }

    /// Пуска `argv` от името на `user` и пази каквото изпише за `owner`.
    @discardableResult
    func capture(argv: [String], environment: ProcessEnvironment, user: ProcessIdentity?,
                 owner: ProcessIdentity?, seconds: Double = 5) -> Bool {
        guard prepare(), let bytes = output(of: argv, environment: environment, user: user, seconds: seconds),
              let newline = bytes.prefix(64).firstIndex(of: 10),
              BackgroundSettings(String(decoding: bytes[..<newline], as: UTF8.self)) != nil else {
            logger.debug("The desktop background was not captured\n")
            return false
        }
        return write(Array(bytes[(newline + 1)...]), as: Self.imageName, owner: owner)
            && write(Array(bytes[...newline]), as: Self.settingsName, owner: owner)
    }

    /// nil при грешка, твърде много байтове или изтекло време.
    private func output(of argv: [String], environment: ProcessEnvironment, user: ProcessIdentity?,
                        seconds: Double) -> [UInt8]? {
        var fds: [Int32] = [-1, -1]
        guard pipe(&fds) == 0 else { return nil }
        defer { close(fds[0]) }
        let pid = ProcessLauncher(argv: argv, environment: environment, identity: user,
                                  output: fds[1]).start(logger: logger)
        close(fds[1])
        guard let pid else { return nil }

        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        let deadline = monotonicSeconds() + seconds
        var complete = false
        while bytes.count <= Self.maxBytes {
            let left = deadline - monotonicSeconds()
            guard left > 0 else { break }
            var fd = pollfd(fd: fds[0], events: Int16(POLLIN), revents: 0)
            guard poll(&fd, 1, Int32(left * 1000) + 1) > 0 else { continue }
            let count = read(fds[0], &chunk, chunk.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { complete = count == 0; break }
            bytes += chunk[0..<count]
        }
        if !complete { kill(-pid, SIGKILL) }
        return waitForExit(pid).exitCode == 0 && complete ? bytes : nil
    }
}
