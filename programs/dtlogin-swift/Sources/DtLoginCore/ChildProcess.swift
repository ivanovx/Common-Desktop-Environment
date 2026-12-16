// Порт на CleanUpChild() от dtlogin/util.c
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum ChildProcess {
    /// Извиква се в дъщерен процес веднага след fork().
    ///
    /// - Нова група процеси (setpgid(0,0) вместо Linux-ския setpgrp()).
    /// - Сигналите, които демонът обработва, се връщат към подразбиращото се.
    /// - Маската на блокираните сигнали се изчиства (в C само на BSD с sigsetmask(0);
    ///   тук на всички платформи, защото е безвредно в нов процес).
    /// - `closeOnFork` замества CloseOnFork() от dm.c, докато не е портнат.
    public static func cleanUp(closeOnFork: () -> Void) {
        _ = setpgid(0, 0)

        var empty = sigset_t()
        sigemptyset(&empty)
        _ = sigprocmask(SIG_SETMASK, &empty, nil)

        for sig in [SIGCHLD, SIGTERM, SIGPIPE, SIGALRM, SIGHUP] {
            _ = signal(sig, SIG_DFL)
        }
        closeOnFork()
    }
}
