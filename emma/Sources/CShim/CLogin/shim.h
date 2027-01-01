/* What a login needs from the system beyond POSIX. Only FreeBSD has work
   here: on Linux the PAM modules do the same (pam_limits, pam_loginuid). */
#include <sys/types.h>
#include <pwd.h>
#include <time.h>
#include <unistd.h>
#if defined(__FreeBSD__)
#include <login_cap.h>
#include <sys/procctl.h>
#include <sys/resource.h>
#include <sys/wait.h>
#endif

/* In the new process of a session, still as root and before setpgid():
   a session of its own with the name of `user` for getlogin(2), and the
   limits, priority and umask of login.conf(5). The caller sets the groups
   and the user. 0 when done. */
static inline int eds_start_login_session(const char *user) {
#if defined(__FreeBSD__)
    struct passwd *entry = getpwnam(user);
    if (entry == NULL || setsid() == -1 || setlogin(user) != 0) return -1;
    return setusercontext(NULL, entry, entry->pw_uid,
                          LOGIN_SETLOGINCLASS | LOGIN_SETRESOURCES | LOGIN_SETPRIORITY
                          | LOGIN_SETCPUMASK | LOGIN_SETUMASK);
#else
    (void)user;
    return 0;
#endif
}

/* When a password that `user` chooses now must be changed again
   ("passwordtime" of login.conf), in seconds since 1970; 0 for never. */
static inline long long eds_next_password_change(const char *user) {
#if defined(__FreeBSD__)
    struct passwd *entry = getpwnam(user);
    login_cap_t *settings = entry == NULL ? NULL : login_getpwclass(entry);
    if (settings == NULL) return 0;
    rlim_t seconds = login_getcaptime(settings, "passwordtime", 0, 0);
    login_close(settings);
    return seconds > 0 && seconds != RLIM_INFINITY ? (long long)time(NULL) + (long long)seconds : 0;
#else
    (void)user;
    return 0;
#endif
}

/* No other process may debug this one or read its memory. */
static inline void eds_deny_tracing(void) {
#if defined(__FreeBSD__)
    int setting = PROC_TRACE_CTL_DISABLE;
    (void)procctl(P_PID, getpid(), PROC_TRACE_CTL, &setting);
#endif
}
