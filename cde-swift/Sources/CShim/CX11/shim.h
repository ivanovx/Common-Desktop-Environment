#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <X11/cursorfont.h>
#include <X11/Xresource.h>
#include <X11/keysym.h>
#include <X11/XKBlib.h>
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
/* kqueue, for programs that watch folders (dtfile). `kevent` names both
   a function and a struct, which Swift cannot tell apart: use these. */
#include <stddef.h>
#include <sys/types.h>
#include <sys/event.h>
#include <sys/sysctl.h>
#include <time.h>

/* Tells `queue` when the folder open as `folder` changes. */
static inline int cde_kqueue_watch_folder(int queue, int folder) {
    struct kevent change;
    EV_SET(&change, folder, EVFILT_VNODE, EV_ADD | EV_ENABLE | EV_CLEAR,
           NOTE_WRITE | NOTE_EXTEND | NOTE_ATTRIB | NOTE_DELETE | NOTE_RENAME | NOTE_LINK, 0, NULL);
    return kevent(queue, &change, 1, NULL, 0, NULL);
}

/* Takes every event waiting in `queue`, without blocking. */
static inline void cde_kqueue_drain(int queue) {
    struct kevent events[32];
    struct timespec now = {0, 0};
    while (kevent(queue, NULL, 0, events, 32, &now) > 0) {}
}
#endif
