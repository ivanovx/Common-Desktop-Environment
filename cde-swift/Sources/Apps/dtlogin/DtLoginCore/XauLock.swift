#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Заключване с двойка файлове <файл>-c и <файл>-l (XauLockAuth/XauUnlockAuth).
public enum XauLock {
    /// `dead`: заключване по-старо от толкова секунди се счита за изоставено.
    public static func lock(_ path: String, retries: Int, timeout: Int, dead: Int,
                            sleeper: (Int) -> Void = xauSleep) -> XauLockStatus {
        let creatName = path + "-c", linkName = path + "-l"

        var st = stat()
        if stat(creatName, &st) == 0 {
            let now = Int(time(nil))
            var ctime = Int(st.st_ctim.tv_sec)
            if ctime > now { ctime = 0 }              // от бъдещето: счита се за старо
            if now - ctime > dead {
                _ = remove(creatName)
                _ = remove(linkName)
            }
        }

        var remaining = retries
        var created = false
        while remaining > 0 {
            if !created {
                let fd = open(creatName, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
                if fd != -1 {
                    close(fd)
                    created = true
                } else if errno != EACCES {
                    return .error
                }
            }
            if created {
                if link(creatName, linkName) != -1 { return .success }
                if errno == ENOENT { created = false; continue }
                if errno != EEXIST { return .error }
            }
            sleeper(timeout)
            remaining -= 1
        }
        return .timeout
    }

    public static func unlock(_ path: String) {
        _ = remove(path + "-c")
        _ = remove(path + "-l")
    }
}
