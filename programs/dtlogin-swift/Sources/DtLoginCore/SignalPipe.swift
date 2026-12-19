// Сигналите на демона и на процеса за дисплея, превърнати в дескриптор.
//
// В C обработчиците правеха siglongjmp или цялата работа на място; черновата на
// dm.c само вдигаше флагове, но сигнал, дошъл между проверката на флага и
// блокиращото извикване, се губеше до следващото събитие. Тук обработчикът
// вдига флаг и пише един байт в тръба, а всяко чакане е poll() и върху нея.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

private var signalWriteFd: Int32 = -1
private var sawHangup: Int32 = 0
private var sawChild: Int32 = 0
private var sawTerminate: Int32 = 0

private func signalPipeHandler(_ number: Int32) {
    let saved = errno
    switch number {
    case SIGHUP: sawHangup = 1
    case SIGCHLD: sawChild = 1
    default: sawTerminate = number
    }
    var byte: UInt8 = 1
    _ = write(signalWriteFd, &byte, 1)
    errno = saved
}

public enum SignalPipe {
    /// Дескрипторът за четене; -1 преди install().
    public private(set) static var readFd: Int32 = -1

    /// Поема `signals`. В дете след fork() тръбата се създава наново, за да не
    /// се делят байтовете с родителя.
    public static func install(_ signals: [Int32]) {
        if readFd != -1 { close(readFd); close(signalWriteFd) }
        var fds: [Int32] = [-1, -1]
        guard pipe(&fds) == 0 else { return }
        for fd in fds {
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        }
        readFd = fds[0]
        signalWriteFd = fds[1]
        sawHangup = 0; sawChild = 0; sawTerminate = 0
        // signal() на glibc и BSD е със SA_RESTART: чакането се прекратява от тръбата.
        for number in signals { _ = signal(number, signalPipeHandler) }
    }

    public static func ignore(_ number: Int32) { _ = signal(number, SIG_IGN) }

    /// Изчаква сигнал, данни на `fd` или изтичане на `seconds` (nil = безкрайно).
    /// true, ако на `fd` има данни или край.
    @discardableResult
    public static func wait(for fd: Int32 = -1, seconds: Double? = nil) -> Bool {
        var fds = [pollfd(fd: readFd, events: Int16(POLLIN), revents: 0),
                   pollfd(fd: fd, events: Int16(POLLIN), revents: 0)]
        let ms = seconds.map { Int32(max(0, min($0 * 1000, Double(Int32.max)))) } ?? -1
        guard poll(&fds, 2, ms) > 0 else { return false }
        if fds[0].revents != 0 { drain() }
        return fds[1].revents != 0
    }

    public static func drain() {
        guard readFd != -1 else { return }
        var buffer = [UInt8](repeating: 0, count: 64)
        while read(readFd, &buffer, buffer.count) > 0 {}
    }

    /// Прочита и сваля флага.
    public static func takeHangup() -> Bool { defer { sawHangup = 0 }; return sawHangup != 0 }
    public static func takeChild() -> Bool { defer { sawChild = 0 }; return sawChild != 0 }
    /// Номерът на SIGTERM/SIGINT или nil.
    public static func takeTerminate() -> Int32? {
        defer { sawTerminate = 0 }
        return sawTerminate == 0 ? nil : sawTerminate
    }
}
