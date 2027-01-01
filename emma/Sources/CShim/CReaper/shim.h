/* The process that inherits the orphans of a session: Linux calls it a
   subreaper, FreeBSD a reaper. */
#include <signal.h>
#include <stddef.h>
#include <sys/types.h>
#include <unistd.h>
#if defined(__linux__)
#include <sys/prctl.h>
#elif defined(__FreeBSD__)
#include <sys/procctl.h>
#include <sys/wait.h>
#endif

/* Processes whose parent ends become children of this one. 0 when done. */
static inline int eds_become_reaper(void) {
#if defined(__linux__)
    return prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0);
#elif defined(__FreeBSD__)
    return procctl(P_PID, getpid(), PROC_REAP_ACQUIRE, NULL);
#else
    return -1;
#endif
}

/* `number` comes to this process when its parent ends. */
static inline void eds_signal_when_parent_ends(int number) {
#if defined(__linux__)
    (void)prctl(PR_SET_PDEATHSIG, number, 0, 0, 0);
#elif defined(__FreeBSD__)
    (void)procctl(P_PID, 0, PROC_PDEATHSIG_CTL, &number);
#else
    (void)number;
#endif
}

/* Sends `number` to all the descendants of this reaper. -1 where the
   system cannot do that by itself. */
static inline int eds_signal_descendants(int number) {
#if defined(__FreeBSD__)
    struct procctl_reaper_kill request = { .rk_sig = number };
    (void)procctl(P_PID, getpid(), PROC_REAP_KILL, &request);
    return 0;
#else
    (void)number;
    return -1;
#endif
}
