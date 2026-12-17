/*
 * wmclose - press the frame X button of every managed window.
 *
 * Build:  cc -O2 -o wmclose wmclose.c -lX11
 * Run:    DISPLAY=:5 ./wmclose [delay-ms]
 *
 * Reads _NET_CLIENT_LIST, finds each client's frame (its parent), computes the
 * close control from the default dtwm FrameMetrics (border 4, title 30,
 * control 15, inset 8) and sends ButtonPress/ButtonRelease to the frame, the
 * same events the WM receives from a real click on the X button.
 */
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int on_error(Display *display, XErrorEvent *error)
{
    (void)display;
    (void)error;
    return 0;
}

static void sleep_ms(int ms)
{
    struct timespec pause = {ms / 1000, (ms % 1000) * 1000000L};
    nanosleep(&pause, NULL);
}

static void send_button(Display *display, Window frame, int type, int x, int y, int x_root, int y_root)
{
    XEvent event;
    memset(&event, 0, sizeof event);
    event.xbutton.type = type;
    event.xbutton.window = frame;
    event.xbutton.root = DefaultRootWindow(display);
    event.xbutton.subwindow = None;
    event.xbutton.time = CurrentTime;
    event.xbutton.x = x;
    event.xbutton.y = y;
    event.xbutton.x_root = x_root;
    event.xbutton.y_root = y_root;
    event.xbutton.button = Button1;
    event.xbutton.state = type == ButtonRelease ? Button1Mask : 0;
    event.xbutton.same_screen = True;
    XSendEvent(display, frame, False, type == ButtonPress ? ButtonPressMask : ButtonReleaseMask, &event);
    XFlush(display);
}

int main(int argc, char **argv)
{
    int delay = argc > 1 ? atoi(argv[1]) : 150;
    Display *display = XOpenDisplay(NULL);
    if (!display) return 1;
    XSetErrorHandler(on_error);
    Atom client_list = XInternAtom(display, "_NET_CLIENT_LIST", False);
    Atom type;
    int format;
    unsigned long count = 0, remaining = 0;
    unsigned char *data = NULL;
    if (XGetWindowProperty(display, DefaultRootWindow(display), client_list, 0, 1024, False,
                           XA_WINDOW, &type, &format, &count, &remaining, &data) != Success || !data) {
        printf("no _NET_CLIENT_LIST\n");
        return 1;
    }
    Window *clients = (Window *)data;
    printf("closing %lu managed windows\n", count);
    for (unsigned long i = 0; i < count; i++) {
        Window root, parent, *children = NULL;
        unsigned int child_count = 0;
        if (!XQueryTree(display, clients[i], &root, &parent, &children, &child_count)) continue;
        if (children) XFree(children);
        if (parent == root) continue; /* desktop/dock window, not framed */
        XWindowAttributes attributes;
        if (!XGetWindowAttributes(display, parent, &attributes)) continue;
        int border = 4, title = 30, size = 15, inset = 8;
        int x = attributes.width - border - inset - size + size / 2;
        int y = border + (title - size) / 2 + size / 2;
        char *name = NULL;
        XFetchName(display, clients[i], &name);
        printf("  click X on 0x%lx (%s) frame 0x%lx at %d,%d\n", clients[i], name ? name : "?", parent, x, y);
        if (name) XFree(name);
        send_button(display, parent, ButtonPress, x, y, attributes.x + x, attributes.y + y);
        sleep_ms(30);
        send_button(display, parent, ButtonRelease, x, y, attributes.x + x, attributes.y + y);
        sleep_ms(delay);
    }
    XFree(data);
    XCloseDisplay(display);
    return 0;
}
