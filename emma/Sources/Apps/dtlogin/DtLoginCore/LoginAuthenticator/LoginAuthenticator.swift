// Входът през PAM (libs/pam-swift). Заменя pam_svc.c.
//
// Една транзакция живее от името на потребителя до края на сесията:
//   authenticate -> acct_mgmt (и смяна на изтекла парола) -> setcred ->
//   open_session -> ... -> close_session -> setcred(DELETE) -> end
// Въпросите и съобщенията на модулите отиват направо на екрана за вход. В C
// паролата се искаше предварително и всеки друг въпрос получаваше нея за отговор.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public protocol LoginAuthenticator {
    func login(display: ManagedDisplay, name: String, prompter: LoginPrompter) -> LoginAttempt
}

let incorrectLogin = "Login incorrect; please try again."

/// Групите са в процеса на дисплея, преди setcred, за да може модул (pam_group) да
/// добави свои; процесът на сесията ги наследява.
func setGroups(_ identity: ProcessIdentity, logger: Logger) -> Bool {
    guard geteuid() == 0, initgroups(identity.user, identity.gid) != 0 else { return true }
    logger.error("initgroups(\(identity.user)) failed: \(String(cString: strerror(errno)))\n")
    return false
}
