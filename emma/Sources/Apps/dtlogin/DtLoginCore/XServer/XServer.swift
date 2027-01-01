// Порт на dtlogin/reset.c (pseudoReset) и dtlogin/server.c
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Разлики от C:
//  - sigsetjmp/alarm са заменени с runWithTimeout (виж Timeout.swift)
//  - serverPause чака SIGUSR1 със sigtimedwait и проверява сървъра с
//    waitpid(serverPid, WNOHANG). C чакаше с wait() и изяждаше изходния статус на
//    ВСЕКИ дъщерен процес; тук другите деца остават за главния цикъл.
//  - openDelay = 0 в C значеше "чакай безкрайно SIGUSR1" (alarm(0)); тук не се чака.
//  - празни аргументи на сървъра се откриват преди fork(), не в детето
//  - "-auth <файл>" се добавя като два аргумента, а не се реже по интервали
//  - детето е минимално: вика само cleanUp, setgid, setuid, signal, execve.
//    Грешката от execve се пише директно в stderr (пренасочен към лога).
//  - Solaris (solaris_setdevperm, OPENWINHOME) и AIX (ODMDIR, XTOEXEC) са махнати.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// LogOpenError: колко често да се логва неуспех при отваряне (1 = логвай).
public func logOpenError(count: Int) -> Bool {
    if count <= 10 { return true }
    if count <= 100 && count % 10 == 0 { return true }
    if count <= 500 && count % 50 == 0 { return true }
    if count % 100 == 0 { return true }
    return false
}

func monotonicSeconds() -> Double {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    return Double(ts.tv_sec) + Double(ts.tv_nsec) / 1_000_000_000
}

func withCStrings<R>(
    _ strings: [String],
    _ body: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> R
) -> R {
    var pointers: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) }
    pointers.append(nil)
    defer { for p in pointers { free(p) } }
    return pointers.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
}

// MARK: pseudoReset

/// killWindows: убива клиентите, докато коренът има деца.
func killWindows(_ conn: XConnection, window: UInt, logger: Logger) {
    while let children = conn.queryTree(window: window), !children.isEmpty {
        for child in children {
            logger.debug("Calling XKillClient() for window 0x\(String(child, radix: 16))\n")
            conn.killClient(child)
        }
    }
}

/// pseudoReset: "рестарт" на сървъра чрез убиване на всички клиенти на всеки екран.
/// Най-много 30 секунди.
public func pseudoReset(_ conn: XConnection, logger: Logger, timeout: Double = 30) {
    conn.setIgnoreErrors(true)

    let result: TimedResult<Void> = runWithTimeout(seconds: timeout) {
        for screen in 0..<conn.screenCount {
            logger.debug("Pseudo reset screen \(screen)\n")
            killWindows(conn, window: conn.rootWindow(screen: screen), logger: logger)
        }
        logger.debug("Before XSync\n")
        conn.sync(discard: false)
    }
    if case .timedOut = result {
        logger.error(logger.messages.message(set: 4, number: 23,
                                             default: "Pseudo reset timed out.\n"))
    }

    conn.setIgnoreErrors(false)
    logger.debug("pseudoReset() done\n")
}
