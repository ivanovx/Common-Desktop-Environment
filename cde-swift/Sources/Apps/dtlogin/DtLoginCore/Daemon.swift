// Порт на dtlogin/daemon.c (BecomeDaemon)
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later.
// Този файл е производно произведение и остава под LGPL-2.0-or-later.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum Daemon {
    /// Превръща процеса в демон: fork, нова сесия, без контролен терминал,
    /// стандартните дескриптори сочат към /dev/null.
    ///
    /// Разлики от C версията:
    ///  - setsid() вместо setpgrp() + ioctl(TIOCNOTTY): прави и двете неща
    ///  - /dev/null вместо "/" за fd 0..2 (запис вече не дава EBADF)
    ///  - грешка във fork() е фатална, а не се игнорира
    public static func become() {
        let pid = fork()
        if pid < 0 { exit(1) }      // fork пропадна
        if pid > 0 { exit(0) }      // родителят приключва

        guard setsid() >= 0 else { exit(1) }

        close(0); close(1); close(2)

        // Първият свободен дескриптор след close(0) е 0.
        let fd = open("/dev/null", O_RDWR)
        guard fd >= 0 else { exit(1) }
        _ = dup2(fd, 1)
        _ = dup2(fd, 2)
        if fd > 2 { close(fd) }
    }
}
