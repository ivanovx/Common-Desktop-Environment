#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension DisplayManager {
    // MARK: pid файл

    /// StorePid: 0 при успех, -1 при грешка, >0 pid на работещ друг dtlogin.
    public func storePid() -> Int {
        guard let path = config.pidFile, !path.isEmpty else { return 0 }

        pidFd = open(path, O_RDWR)
        if pidFd == -1 && errno == ENOENT {
            let created = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
            if created != -1 { close(created) }
            pidFd = open(path, O_RDWR)
        }
        if pidFd == -1 {
            logger.error("Process ID file \(path) cannot be opened\n")
            return -1
        }

        var oldPid = -1
        if let bytes = readAllFromStart(pidFd) {
            let digits = String(decoding: bytes, as: UTF8.self)
            let parsed = ResourceValue.cInt(digits)
            let hasNumber = digits.drop(while: { $0 == " " || $0 == "\n" || $0 == "\t" })
                .first.map { $0.isNumber || $0 == "-" || $0 == "+" } ?? false
            oldPid = hasNumber ? parsed : -1
        }
        lseek(pidFd, 0, SEEK_SET)

        if config.lockPidFile {
            if lockf(pidFd, F_TLOCK, 0) == -1 {
                return (errno == EAGAIN || errno == EACCES) ? oldPid : -1
            }
        }
        let truncated = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)       // creat(pidFile, 0644)
        if truncated != -1 { close(truncated) }
        writeAll(fd: pidFd, "\(getpid())\n")
        registerCloseOnFork(pidFd)
        return 0
    }

    private func readAllFromStart(_ fd: Int32) -> [UInt8]? {
        lseek(fd, 0, SEEK_SET)
        return readAll(fd: fd)
    }

    public func unlockPidFile() {
        if config.lockPidFile { _ = lockf(pidFd, F_ULOCK, 0) }
        close(pidFd)
    }

    // MARK: директории

    /// dtMakeDefaultDir
    public func makeDefaultDirectories() {
        let top = loader.defaults.paths.logfilesTop
        mkdirIfNeeded("/var", 0o755, force: false)
        mkdirIfNeeded(top, 0o755, force: true)
        mkdirIfNeeded(top + "/tmp", 0o755, force: true)
        mkdirIfNeeded(top + "/appconfig", 0o755, force: true)
        mkdirIfNeeded(top + "/appconfig/appmanager", 0o755, force: true)
    }

    func mkdirIfNeeded(_ dir: String, _ mode: mode_t, force: Bool) {
        var st = stat()
        if stat(dir, &st) != 0 {
            if mkdir(dir, mode) == 0 {
                chmod(dir, mode)                         // umask не е нула
                logger.debug("Created dir \(dir)\n")
            } else {
                logger.error("Unable to create dir \(dir)\n")
            }
        } else if force && (st.st_mode & mode) != mode {
            if chmod(dir, st.st_mode | mode) == 0 {
                logger.debug("Set permissions on \(dir)\n")
            } else {
                logger.error("Unable to set permissions on \(dir)\n")
            }
        }
    }
}
