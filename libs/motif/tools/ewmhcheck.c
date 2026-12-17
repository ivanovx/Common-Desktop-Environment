/*
 * ewmhcheck: protocol conformance checks for dtwm against a live X server.
 *
 * Covers the ICCCM/EWMH behaviour the Swift WM implements beyond basic
 * management: supporting-WM check window, window types, fullscreen,
 * sticky, _NET_MOVERESIZE_WINDOW, synthetic ConfigureNotify for no-op
 * requests, SHAPE frames, the sync-request counter handshake setup, and
 * initial _NET_WM_STATE.
 *
 * Build: cc -O2 -o ewmhcheck ewmhcheck.c -lX11 -lXext
 * Run:   DISPLAY=:7 ./ewmhcheck      (with dtwm already running)
 */
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/shape.h>
#include <X11/extensions/sync.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static Display *dpy;
static Window root;
static int failures;

#define CHECK(cond, ...) do { \
    if (cond) { printf("PASS "); } else { printf("FAIL "); failures++; } \
    printf(__VA_ARGS__); printf("\n"); fflush(stdout); \
} while (0)

static Atom A(const char *name) { return XInternAtom(dpy, name, False); }

static void sleep_ms(int ms) {
    struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };
    nanosleep(&ts, NULL);
}

static long *get_longs(Window w, Atom prop, Atom type, unsigned long *count) {
    Atom actual; int format; unsigned long n, after; unsigned char *data = NULL;
    *count = 0;
    if (XGetWindowProperty(dpy, w, prop, 0, 1024, False, type, &actual, &format, &n, &after, &data) != Success
        || format != 32 || !data) {
        if (data) XFree(data);
        return NULL;
    }
    *count = n;
    return (long *)data;
}

static int has_atom(Window w, Atom prop, Atom value) {
    unsigned long n; long *v = get_longs(w, prop, XA_ATOM, &n); int found = 0;
    for (unsigned long i = 0; i < n; i++) if ((Atom)v[i] == value) found = 1;
    if (v) XFree(v);
    return found;
}

static Window create(int w, int h, const char *type) {
    XSetWindowAttributes a; a.event_mask = StructureNotifyMask | PropertyChangeMask;
    Window win = XCreateWindow(dpy, root, 40, 40, w, h, 0, CopyFromParent, InputOutput, CopyFromParent,
                               CWEventMask, &a);
    XStoreName(dpy, win, "ewmhcheck");
    if (type) {
        Atom t = A(type);
        XChangeProperty(dpy, win, A("_NET_WM_WINDOW_TYPE"), XA_ATOM, 32, PropModeReplace, (unsigned char *)&t, 1);
    }
    return win;
}

/* Wait until the WM reparents and maps the window. */
static int map_and_wait(Window win) {
    XMapWindow(dpy, win);
    XFlush(dpy);
    for (int i = 0; i < 200; i++) {
        XWindowAttributes attrs;
        if (XGetWindowAttributes(dpy, win, &attrs) && attrs.map_state == IsViewable) {
            Window r, parent, *children; unsigned int n;
            XQueryTree(dpy, win, &r, &parent, &children, &n);
            if (children) XFree(children);
            if (parent != root) return 1;
        }
        sleep_ms(10);
    }
    return 0;
}

static void client_message(Window win, Atom type, long a, long b, long c, long d, long e) {
    XEvent ev; memset(&ev, 0, sizeof ev);
    ev.xclient.type = ClientMessage; ev.xclient.window = win; ev.xclient.message_type = type;
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = a; ev.xclient.data.l[1] = b; ev.xclient.data.l[2] = c;
    ev.xclient.data.l[3] = d; ev.xclient.data.l[4] = e;
    XSendEvent(dpy, root, False, SubstructureRedirectMask | SubstructureNotifyMask, &ev);
    XFlush(dpy);
}

static void geometry(Window win, int *x, int *y, unsigned *w, unsigned *h) {
    Window r, child; int lx, ly; unsigned bw, depth;
    XGetGeometry(dpy, win, &r, &lx, &ly, w, h, &bw, &depth);
    XTranslateCoordinates(dpy, win, root, 0, 0, x, y, &child);
}

static void settle(void) { XSync(dpy, False); sleep_ms(150); XSync(dpy, False); }

static void test_supporting_window(void) {
    unsigned long n; long *v = get_longs(root, A("_NET_SUPPORTING_WM_CHECK"), XA_WINDOW, &n);
    Window check = (v && n == 1) ? (Window)v[0] : None;
    if (v) XFree(v);
    CHECK(check != None && check != root, "_NET_SUPPORTING_WM_CHECK names a child window (0x%lx)", check);
    if (check == None) return;
    v = get_longs(check, A("_NET_SUPPORTING_WM_CHECK"), XA_WINDOW, &n);
    CHECK(v && n == 1 && (Window)v[0] == check, "check window points to itself");
    if (v) XFree(v);
    Atom type; int format; unsigned long items, after; unsigned char *name = NULL;
    XGetWindowProperty(dpy, check, A("_NET_WM_NAME"), 0, 64, False, A("UTF8_STRING"),
                       &type, &format, &items, &after, &name);
    CHECK(name && items > 0, "check window has _NET_WM_NAME \"%s\"", name ? (char *)name : "");
    if (name) XFree(name);
    CHECK(has_atom(root, A("_NET_SUPPORTED"), A("_NET_WM_MOVERESIZE")), "_NET_SUPPORTED lists _NET_WM_MOVERESIZE");
    CHECK(has_atom(root, A("_NET_SUPPORTED"), A("_NET_WM_STATE_STICKY")), "_NET_SUPPORTED lists _NET_WM_STATE_STICKY");
    v = get_longs(root, A("_NET_DESKTOP_GEOMETRY"), XA_CARDINAL, &n);
    CHECK(v && n == 2 && v[0] == DisplayWidth(dpy, 0), "_NET_DESKTOP_GEOMETRY = %ldx%ld", v ? v[0] : 0, v && n > 1 ? v[1] : 0);
    if (v) XFree(v);
}

static void test_types(void) {
    Window splash = create(200, 120, "_NET_WM_WINDOW_TYPE_SPLASH");
    CHECK(map_and_wait(splash), "splash window managed");
    settle();
    unsigned long n; long *ext = get_longs(splash, A("_NET_FRAME_EXTENTS"), XA_CARDINAL, &n);
    CHECK(ext && n == 4 && ext[0] == 0 && ext[2] == 0, "splash is undecorated (frame extents %ld,%ld,%ld,%ld)",
          ext ? ext[0] : -1, ext && n > 1 ? ext[1] : -1, ext && n > 2 ? ext[2] : -1, ext && n > 3 ? ext[3] : -1);
    if (ext) XFree(ext);
    XDestroyWindow(dpy, splash);

    Window dialog = create(200, 120, "_NET_WM_WINDOW_TYPE_DIALOG");
    CHECK(map_and_wait(dialog), "dialog window managed");
    settle();
    CHECK(!has_atom(dialog, A("_NET_WM_ALLOWED_ACTIONS"), A("_NET_WM_ACTION_MINIMIZE")),
          "dialog cannot be minimized");
    ext = get_longs(dialog, A("_NET_FRAME_EXTENTS"), XA_CARDINAL, &n);
    CHECK(ext && n == 4 && ext[2] > 0, "dialog has a title bar (top extent %ld)", ext ? ext[2] : -1);
    if (ext) XFree(ext);
    XDestroyWindow(dpy, dialog);
    settle();
}

static void test_fullscreen(Window win) {
    int x, y; unsigned w, h;
    geometry(win, &x, &y, &w, &h);
    client_message(win, A("_NET_WM_STATE"), 1, A("_NET_WM_STATE_FULLSCREEN"), 0, 1, 0);
    settle();
    int fx, fy; unsigned fw, fh;
    geometry(win, &fx, &fy, &fw, &fh);
    CHECK(fx == 0 && fy == 0 && (int)fw == DisplayWidth(dpy, 0) && (int)fh == DisplayHeight(dpy, 0),
          "fullscreen covers the screen without frame (%d,%d %ux%u)", fx, fy, fw, fh);
    CHECK(has_atom(win, A("_NET_WM_STATE"), A("_NET_WM_STATE_FULLSCREEN")), "_NET_WM_STATE has FULLSCREEN");
    client_message(win, A("_NET_WM_STATE"), 0, A("_NET_WM_STATE_FULLSCREEN"), 0, 1, 0);
    settle();
    int rx, ry; unsigned rw, rh;
    geometry(win, &rx, &ry, &rw, &rh);
    CHECK(rw == w && rh == h && rx == x && ry == y, "leaving fullscreen restores %ux%u+%d+%d (got %ux%u+%d+%d)",
          w, h, x, y, rw, rh, rx, ry);
}

static void test_sticky(Window win) {
    client_message(win, A("_NET_WM_STATE"), 1, A("_NET_WM_STATE_STICKY"), 0, 1, 0);
    settle();
    unsigned long n; long *d = get_longs(win, A("_NET_WM_DESKTOP"), XA_CARDINAL, &n);
    CHECK(d && n == 1 && ((unsigned long)d[0] & 0xFFFFFFFFUL) == 0xFFFFFFFFUL, "sticky window is on all desktops");
    if (d) XFree(d);
    client_message(win, A("_NET_WM_STATE"), 0, A("_NET_WM_STATE_STICKY"), 0, 1, 0);
    settle();
    d = get_longs(win, A("_NET_WM_DESKTOP"), XA_CARDINAL, &n);
    CHECK(d && n == 1 && ((unsigned long)d[0] & 0xFFFFFFFFUL) != 0xFFFFFFFFUL, "unstick returns to one desktop (%ld)", d ? d[0] : -1);
    if (d) XFree(d);
}

static void test_moveresize_window(Window win) {
    /* gravity static (10) + x,y,w,h present: client position in root. */
    long flags = 10 | (1 << 8) | (1 << 9) | (1 << 10) | (1 << 11);
    client_message(win, A("_NET_MOVERESIZE_WINDOW"), flags, 300, 200, 333, 222);
    settle();
    int x, y; unsigned w, h;
    geometry(win, &x, &y, &w, &h);
    CHECK(w == 333 && h == 222, "_NET_MOVERESIZE_WINDOW resizes to 333x222 (got %ux%u)", w, h);
    CHECK(x == 300 && y == 200, "_NET_MOVERESIZE_WINDOW static gravity places client at 300,200 (got %d,%d)", x, y);
}

static void test_synthetic_configure(Window win) {
    int x, y; unsigned w, h;
    geometry(win, &x, &y, &w, &h);
    XEvent ev;
    while (XCheckTypedWindowEvent(dpy, win, ConfigureNotify, &ev)) {}
    XResizeWindow(dpy, win, w, h); /* no-op request */
    XFlush(dpy);
    int synthetic = 0;
    for (int i = 0; i < 50 && !synthetic; i++) {
        while (XCheckTypedWindowEvent(dpy, win, ConfigureNotify, &ev))
            if (ev.xconfigure.send_event) synthetic = 1;
        sleep_ms(10);
    }
    CHECK(synthetic, "no-op ConfigureRequest answered with synthetic ConfigureNotify (ICCCM 4.1.5)");
}

static void test_shape(void) {
    int event_base, error_base;
    if (!XShapeQueryExtension(dpy, &event_base, &error_base)) { printf("SKIP shape: no extension\n"); return; }
    Window win = create(120, 120, NULL);
    XRectangle rect = { 30, 30, 60, 60 };
    XShapeCombineRectangles(dpy, win, ShapeBounding, 0, 0, &rect, 1, ShapeSet, Unsorted);
    CHECK(map_and_wait(win), "shaped window managed");
    settle();
    Window r, frame, *children; unsigned int n;
    XQueryTree(dpy, win, &r, &frame, &children, &n);
    if (children) XFree(children);
    int bounding, clip, bx, by, cx, cy; unsigned bw, bh, cw, ch;
    XShapeQueryExtents(dpy, frame, &bounding, &bx, &by, &bw, &bh, &clip, &cx, &cy, &cw, &ch);
    CHECK(bounding, "frame of a shaped client is shaped");
    XDestroyWindow(dpy, win);
    settle();
}

static void test_initial_state(void) {
    Window win = create(160, 100, NULL);
    Atom states[2] = { A("_NET_WM_STATE_SKIP_TASKBAR"), A("_NET_WM_STATE_ABOVE") };
    XChangeProperty(dpy, win, A("_NET_WM_STATE"), XA_ATOM, 32, PropModeReplace, (unsigned char *)states, 2);
    CHECK(map_and_wait(win), "window with initial _NET_WM_STATE managed");
    settle();
    CHECK(has_atom(win, A("_NET_WM_STATE"), A("_NET_WM_STATE_SKIP_TASKBAR")), "initial SKIP_TASKBAR kept");
    CHECK(has_atom(win, A("_NET_WM_STATE"), A("_NET_WM_STATE_ABOVE")), "initial ABOVE kept");
    XDestroyWindow(dpy, win);
    settle();
}

static void test_sync_setup(void) {
    int ev, er, major = 3, minor = 0;
    if (!XSyncQueryExtension(dpy, &ev, &er) || !XSyncInitialize(dpy, &major, &minor)) {
        printf("SKIP sync: no extension\n");
        return;
    }
    Window win = create(160, 100, NULL);
    XSyncValue zero; XSyncIntToValue(&zero, 0);
    XSyncCounter counter = XSyncCreateCounter(dpy, zero);
    Atom protocols[2] = { A("WM_DELETE_WINDOW"), A("_NET_WM_SYNC_REQUEST") };
    XSetWMProtocols(dpy, win, protocols, 2);
    long value = (long)counter;
    XChangeProperty(dpy, win, A("_NET_WM_SYNC_REQUEST_COUNTER"), XA_CARDINAL, 32, PropModeReplace,
                    (unsigned char *)&value, 1);
    CHECK(map_and_wait(win), "sync-capable window managed");
    settle();
    /* Moving with _NET_WM_MOVERESIZE needs a pressed button; without one
       the WM must refuse to start a drag (no stuck pointer grab). */
    client_message(win, A("_NET_WM_MOVERESIZE"), 100, 100, 8, 1, 1);
    settle();
    int grab = XGrabPointer(dpy, root, False, ButtonPressMask, GrabModeAsync, GrabModeAsync, None, None, CurrentTime);
    CHECK(grab == GrabSuccess, "_NET_WM_MOVERESIZE without a pressed button leaves the pointer free");
    if (grab == GrabSuccess) XUngrabPointer(dpy, CurrentTime);
    XSyncDestroyCounter(dpy, counter);
    XDestroyWindow(dpy, win);
    settle();
}

int main(void) {
    dpy = XOpenDisplay(NULL);
    if (!dpy) { fprintf(stderr, "cannot open display\n"); return 2; }
    root = DefaultRootWindow(dpy);

    test_supporting_window();
    test_types();
    Window win = create(320, 200, NULL);
    CHECK(map_and_wait(win), "normal window managed");
    settle();
    test_synthetic_configure(win);
    test_fullscreen(win);
    test_sticky(win);
    test_moveresize_window(win);
    XDestroyWindow(dpy, win);
    settle();
    test_shape();
    test_initial_state();
    test_sync_setup();

    printf("%s (%d failures)\n", failures ? "FAILED" : "OK", failures);
    XCloseDisplay(dpy);
    return failures ? 1 : 0;
}
