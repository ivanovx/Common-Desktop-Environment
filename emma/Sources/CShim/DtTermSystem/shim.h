#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#if defined(__FreeBSD__)
#include <libutil.h>
#else
#include <pty.h>
#include <malloc.h>
#endif
#include <termios.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <fcntl.h>
#include <poll.h>

/* The ioctl requests are function-like macros on the BSDs, which Swift
   cannot import: these call them from C everywhere. */
static inline int dtterm_set_controlling_tty(int fd) { return ioctl(fd, TIOCSCTTY, 0); }
static inline int dtterm_set_window_size(int fd, const struct winsize *size) { return ioctl(fd, TIOCSWINSZ, size); }
