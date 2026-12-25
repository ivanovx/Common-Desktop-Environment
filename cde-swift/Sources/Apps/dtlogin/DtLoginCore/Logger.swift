// Порт на dtlogin/error.c: InitErrorLog, CheckErrorFile, SyncErrorFile,
// TrimErrorFile, LogInfo, LogError, LogOutOfMem, Debug
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Вместо printf-подобни функции с глобални променливи: клас Logger със
// конфигурация. Съобщенията се подават вече форматирани (виж MessageFormat).
//
// Разлики от C:
//  - Без файл за грешки C версията мълчаливо губеше LogError/LogInfo.
//    Тук се пише в stderr.
//  - CheckErrorFile() не изтрива лога (creat() го скъсяваше до 0 байта).
//    InitErrorLog() го изтрива при старт, както преди.
//  - Всяко съобщение отваря лога в режим append (вместо freopen(stderr)).
//  - TrimErrorFile() чете целия лог в паметта (до ~200 КБ) и го пренарежда на
//    място; процесите, които държат файла отворен, не губят дескриптора си.
//  - LogPanic/Panic бяха под #if 0 и не са портнати.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct LogConfig {
    /// errorLogFile от resource.c
    public var errorLogFile: String?
    /// errorLogSize: под 1024 е в КБ, иначе в байтове. Таванът е 200 КБ.
    /// (Подравни стойността по подразбиране с resource.c, когато се портне.)
    public var errorLogSize: Int
    /// timeZone от resource.c, става TZ за timestamp-овете
    public var timeZone: String?
    /// debugLevel: над 0 включва Debug()
    public var debugLevel: Int

    public init(errorLogFile: String? = nil, errorLogSize: Int = 50,
                timeZone: String? = nil, debugLevel: Int = 0) {
        self.errorLogFile = errorLogFile
        self.errorLogSize = errorLogSize
        self.timeZone = timeZone
        self.debugLevel = debugLevel
    }
}

public final class Logger {
    public static let shared = Logger()

    public var config: LogConfig
    /// DisplayName: представка "(:0) " в Debug()
    public var displayName: String = ""
    public var messages: MessageCatalog = DefaultMessages()

    // Подменя се в тестовете.
    var writeStdout: (String) -> Void = { writeAll(fd: 1, $0) }
    private var debugAtLineStart = true

    private static let maxLogBytes = 200 * 1024

    public init(config: LogConfig = LogConfig()) {
        self.config = config
    }

    private var logPath: String? {
        guard let p = config.errorLogFile, !p.isEmpty else { return nil }
        return p
    }

    private func noErrorLogMessage(_ path: String) -> String {
        MessageFormat.format(
            messages.message(set: 4, number: 17, default: "Can not open errorLogFile %1$s\n"),
            [path])
    }

    // MARK: инициализация

    /// InitErrorLog: TZ, празен лог и пренасочване на stderr (fd 2) към него.
    public func initErrorLog() {
        if let tz = config.timeZone, tz.utf8.count < 29 {
            setenv("TZ", tz, 1)
        }
        guard let path = logPath else { return }
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o666)
        if fd != -1 {
            if fd != 2 {
                dup2(fd, 2)
                close(fd)
            }
        } else {
            error(noErrorLogMessage(path))
        }
    }

    /// CheckErrorFile: проверка, че логът може да се пише. Съобщава в stderr.
    public func checkErrorFile() {
        if let path = logPath {
            let fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o666)
            if fd != -1 { close(fd) } else { writeAll(fd: 2, noErrorLogMessage(path)) }
        } else {
            writeAll(fd: 2, noErrorLogMessage("\"\""))
        }
    }

    // MARK: файл с грешки

    /// TrimErrorFile: ако логът е над лимита, изхвърля най-старото (до границата
    /// на ред) и оставя около три четвърти от лимита.
    public func trimErrorFile() {
        if config.errorLogSize < 1024 { config.errorLogSize *= 1024 }
        if config.errorLogSize > Logger.maxLogBytes {
            config.errorLogSize = Logger.maxLogBytes
            error(messages.message(set: 4, number: 18,
                default: "TrimErrorLog(): maximum size of error log file is 200Kb.\n"))
        }
        let limit = config.errorLogSize

        guard let path = logPath else { return }
        var st = stat()
        guard stat(path, &st) == 0, Int(st.st_size) > limit else { return }

        let deleteBytes = (Int(st.st_size) - limit) + limit / 4
        debug("TrimErrorLog(): discarding oldest \(deleteBytes) bytes from logfile \(path)\n")

        let fd = open(path, O_RDWR)
        guard fd >= 0 else {
            debug("TrimErrorLog(): Cannot open file \(path), error number = \(errno)\n")
            return
        }
        defer { close(fd) }
        guard let data = readAll(fd: fd), deleteBytes < data.count else { return }

        // Започва от следващия ред, ако има нов ред в рамките на 8191 байта.
        let windowEnd = min(deleteBytes + 8191, data.count)
        var start = deleteBytes
        if let nl = data[deleteBytes..<windowEnd].firstIndex(of: 0x0A) { start = nl + 1 }

        let tail = Array(data[start...])
        var written = 0
        while written < tail.count {
            let n = tail.withUnsafeBytes {
                pwrite(fd, $0.baseAddress! + written, tail.count - written, off_t(written))
            }
            if n < 0 {
                if errno == EINTR { continue }
                return // не режем, за да не загубим данни
            }
            written += n
        }
        _ = ftruncate(fd, off_t(tail.count))
    }

    /// SyncErrorFile(stamp): подрязва лога и добавя текст (с дата, ако `stamp`).
    /// false, ако няма файл или не може да се отвори.
    @discardableResult
    func appendToLog(_ text: String, stamp: Bool) -> Bool {
        guard let path = logPath else { return false }
        trimErrorFile()
        let fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o666)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        writeAll(fd: fd, (stamp ? "\n" + Logger.timestamp() : "") + text)
        return true
    }

    private func emit(_ line: String) {
        if !appendToLog(line, stamp: true) { writeAll(fd: 2, line) }
    }

    /// SyncErrorFile(0): подрязва лога (без да пише нищо).
    public func syncErrorFile() { trimErrorFile() }

    // MARK: съобщения

    public func info(_ message: String) {
        emit("info (pid \(getpid())): \(message)")
    }

    public func error(_ message: String) {
        emit("error (pid \(getpid())): \(message)")
    }

    /// LogOutOfMem: стандартното "out of memory" съобщение, после `message`.
    public func outOfMemory(_ message: String) {
        emit(messages.message(set: 2, number: 16,
                default: "dtlogin: out of memory in routine\n") + message)
    }

    /// Debug: само при debugLevel > 0, на stdout. "(дисплей) " се добавя в
    /// началото на ред, не по средата.
    public func debug(_ message: String) {
        guard config.debugLevel > 0 else { return }
        var out = ""
        if !displayName.isEmpty && debugAtLineStart { out += "(\(displayName)) " }
        out += message
        writeStdout(out)
        debugAtLineStart = message.contains("\n")
    }

    /// ctime(): "Mon Dec 14 12:00:00 2026\n"
    static func timestamp() -> String {
        var t = time(nil)
        var buf = [CChar](repeating: 0, count: 64)
        guard ctime_r(&t, &buf) != nil else { return "\n" }
        return String(cString: buf)
    }
}

// MARK: вход/изход с дескриптори

func writeAll(fd: Int32, _ s: String) {
    let bytes = Array(s.utf8)
    var off = 0
    while off < bytes.count {
        let n = bytes.withUnsafeBytes { write(fd, $0.baseAddress! + off, bytes.count - off) }
        if n < 0 {
            if errno == EINTR { continue }
            return
        }
        off += n
    }
}

func readAll(fd: Int32) -> [UInt8]? {
    var result: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress!, $0.count) }
        if n < 0 {
            if errno == EINTR { continue }
            return nil
        }
        if n == 0 { return result }
        result.append(contentsOf: chunk[0..<n])
    }
}

func readFileBytes(_ path: String) -> [UInt8]? {
    let fd = open(path, O_RDONLY)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    return readAll(fd: fd)
}
