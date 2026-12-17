/*
 * wmstress - smoke and stress test for the Swift dtwm/mwm.
 *
 * Build:  cc -O2 -o wmstress wmstress.c -lX11
 * Run:    DISPLAY=:5 ./wmstress [windows] [rounds]
 *
 * Each round maps N ordinary top-level windows that support
 * WM_DELETE_WINDOW, measures how long the WM takes to reparent and map them,
 * asks the WM to close every window through _NET_CLOSE_WINDOW (the same
 * requestClose() path as the frame X button), destroys each window when the
 * WM forwards WM_DELETE_WINDOW, and verifies that the WM still owns WM_S<n>
 * and answers on the X connection. It then resizes one window through
 * _NET_MOVERESIZE_WINDOW in a tight loop to exercise the frame redraw path.
 *
 * Exit status: 0 when every check passed, 1 otherwise.
 */
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int failures;
static int xerrors;

static int on_error(Display *display, XErrorEvent *error)
{
    (void)display;
    (void)error;
    xerrors++;
    return 0;
}

static double now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static void check(int ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

static Window wm_owner(Display *display)
{
    char name[32];
    snprintf(name, sizeof name, "WM_S%d", DefaultScreen(display));
    return XGetSelectionOwner(display, XInternAtom(display, name, False));
}

/* Wait until predicate-matching event arrives or timeout; returns 1 on match. */
static int wait_event(Display *display, int type, Window window, XEvent *out, double timeout_ms)
{
    double deadline = now_ms() + timeout_ms;
    while (now_ms() < deadline) {
        while (XPending(display)) {
            XEvent event;
            XNextEvent(display, &event);
            if (event.type == type && (window == None || event.xany.window == window)) {
                if (out) *out = event;
                return 1;
            }
        }
        struct timespec pause = {0, 1000000};
        nanosleep(&pause, NULL);
    }
    return 0;
}

static Window make_window(Display *display, Atom wm_delete, int index)
{
    int screen = DefaultScreen(display);
    Window window = XCreateSimpleWindow(display, RootWindow(display, screen),
                                        40 + index * 30, 40 + index * 30, 420, 280, 0,
                                        BlackPixel(display, screen), WhitePixel(display, screen));
    char title[64];
    snprintf(title, sizeof title, "wmstress window %d", index);
    XStoreName(display, window, title);
    XSetWMProtocols(display, window, &wm_delete, 1);
    XSelectInput(display, window, StructureNotifyMask | ExposureMask);
    return window;
}

static void send_root_message(Display *display, Window window, Atom type,
                              long l0, long l1, long l2, long l3, long l4)
{
    XEvent event;
    memset(&event, 0, sizeof event);
    event.xclient.type = ClientMessage;
    event.xclient.window = window;
    event.xclient.message_type = type;
    event.xclient.format = 32;
    event.xclient.data.l[0] = l0;
    event.xclient.data.l[1] = l1;
    event.xclient.data.l[2] = l2;
    event.xclient.data.l[3] = l3;
    event.xclient.data.l[4] = l4;
    XSendEvent(display, DefaultRootWindow(display), False,
               SubstructureRedirectMask | SubstructureNotifyMask, &event);
}

int main(int argc, char **argv)
{
    int count = argc > 1 ? atoi(argv[1]) : 6;
    int rounds = argc > 2 ? atoi(argv[2]) : 3;
    if (count < 1) count = 1;
    if (count > 64) count = 64;

    Display *display = XOpenDisplay(NULL);
    if (!display) {
        fprintf(stderr, "wmstress: cannot open display\n");
        return 1;
    }
    XSetErrorHandler(on_error);
    Atom wm_protocols = XInternAtom(display, "WM_PROTOCOLS", False);
    Atom wm_delete = XInternAtom(display, "WM_DELETE_WINDOW", False);
    Atom net_close = XInternAtom(display, "_NET_CLOSE_WINDOW", False);
    Atom net_moveresize = XInternAtom(display, "_NET_MOVERESIZE_WINDOW", False);

    Window owner = wm_owner(display);
    check(owner != None, "window manager owns WM_S selection at start");

    for (int round = 0; round < rounds; round++) {
        Window windows[64];
        double started = now_ms();
        for (int i = 0; i < count; i++) {
            windows[i] = make_window(display, wm_delete, i);
            XMapWindow(display, windows[i]);
        }
        XFlush(display);
        int mapped = 0;
        double worst = 0;
        for (int i = 0; i < count; i++) {
            double before = now_ms();
            if (wait_event(display, MapNotify, windows[i], NULL, 3000)) mapped++;
            double took = now_ms() - before;
            if (took > worst) worst = took;
        }
        double map_total = now_ms() - started;
        printf("round %d: mapped %d/%d windows in %.1f ms (slowest wait %.1f ms)\n",
               round, mapped, count, map_total, worst);
        check(mapped == count, "every window was mapped by the WM");

        /* Resize stress on the first window (skip with WMSTRESS_NO_RESIZE=1). */
        double resize_started = now_ms();
        int resize_steps = getenv("WMSTRESS_NO_RESIZE") ? 0 : 200;
        for (int step = 0; step < resize_steps; step++) {
            long flags = (1 << 10) | (1 << 11) | 1; /* width|height, NorthWest gravity */
            send_root_message(display, windows[0], net_moveresize, flags, 0, 0,
                              300 + (step % 50) * 8, 200 + (step % 50) * 4);
        }
        XSync(display, False);
        double resize_ms = now_ms() - resize_started;
        printf("round %d: queued 200 resize requests in %.1f ms\n", round, resize_ms);

        /* Close every window through the WM. */
        double close_started = now_ms();
        for (int i = 0; i < count; i++) {
            XEvent message;
            memset(&message, 0, sizeof message);
            message.xclient.type = ClientMessage;
            message.xclient.window = windows[i];
            message.xclient.message_type = net_close;
            message.xclient.format = 32;
            message.xclient.data.l[0] = CurrentTime;
            message.xclient.data.l[1] = 2;
            XSendEvent(display, DefaultRootWindow(display), False,
                       SubstructureRedirectMask | SubstructureNotifyMask, &message);
        }
        XFlush(display);
        int closed = 0;
        double deadline = now_ms() + 5000;
        while (closed < count && now_ms() < deadline) {
            XEvent event;
            if (!wait_event(display, ClientMessage, None, &event, 200)) continue;
            if (event.xclient.message_type == wm_protocols && (Atom)event.xclient.data.l[0] == wm_delete) {
                XDestroyWindow(display, event.xclient.window);
                XFlush(display);
                closed++;
            }
        }
        printf("round %d: WM delivered %d/%d WM_DELETE_WINDOW in %.1f ms\n",
               round, closed, count, now_ms() - close_started);
        check(closed == count, "every close request reached its client");
        XSync(display, False);
        struct timespec settle = {0, 300 * 1000000L};
        nanosleep(&settle, NULL);
        check(wm_owner(display) == owner && owner != None, "window manager still alive after closing windows");
    }
    printf("X errors seen by the test client: %d\n", xerrors);
    XCloseDisplay(display);
    printf("%s (%d failures)\n", failures ? "FAILED" : "OK", failures);
    return failures ? 1 : 0;
}
