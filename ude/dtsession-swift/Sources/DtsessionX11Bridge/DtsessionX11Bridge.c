#include "DtsessionX11Bridge.h"
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>

struct DtsessionWMBridge {
    Display *display;
    Window root;
    Window session_window;
    Atom window_info;
    Atom wm_protocol;
    Atom wm_ready;
    Atom wm_exit_session;
    Atom wm_lock_display;
    Atom session_manager;
    char *session_manager_value;
};

DtsessionWMBridge *dtsession_wm_bridge_open(const char *display_name) {
    XInitThreads();
    Display *display = XOpenDisplay(display_name && *display_name ? display_name : NULL);
    if (!display) return NULL;

    DtsessionWMBridge *bridge = calloc(1, sizeof(*bridge));
    if (!bridge) { XCloseDisplay(display); return NULL; }
    bridge->display = display;
    bridge->root = DefaultRootWindow(display);
    bridge->session_window = XCreateSimpleWindow(display, bridge->root, 0, 0, 1, 1, 0, 0, 0);
    bridge->window_info = XInternAtom(display, "_DT_SM_WINDOW_INFO", False);
    bridge->wm_protocol = XInternAtom(display, "_DT_SM_WM_PROTOCOL", False);
    bridge->wm_ready = XInternAtom(display, "_DT_WM_READY", False);
    bridge->wm_exit_session = XInternAtom(display, "_DT_WM_EXIT_SESSION", False);
    bridge->wm_lock_display = XInternAtom(display, "_DT_WM_LOCK_DISPLAY", False);
    bridge->session_manager = XInternAtom(display, "SESSION_MANAGER", False);

    /* CDE property layout is two 32-bit CARDINALs: flags, session-manager XID. */
    unsigned long info[2] = {0, bridge->session_window};
    XChangeProperty(display, bridge->root, bridge->window_info, bridge->window_info,
                    32, PropModeReplace, (unsigned char *)info, 2);
    XFlush(display);
    return bridge;
}

int dtsession_wm_bridge_set_session_manager(DtsessionWMBridge *bridge, const char *network_ids) {
    if (!bridge || !network_ids || !*network_ids) return 0;
    char *copy = strdup(network_ids);
    if (!copy) return 0;
    XChangeProperty(bridge->display, bridge->root, bridge->session_manager, XA_STRING,
                    8, PropModeReplace, (const unsigned char *)network_ids,
                    (int)strlen(network_ids));
    XFlush(bridge->display);
    free(bridge->session_manager_value);
    bridge->session_manager_value = copy;
    return 1;
}

void dtsession_wm_bridge_clear_session_manager(DtsessionWMBridge *bridge) {
    if (!bridge) return;
    Atom type = None;
    int format = 0;
    unsigned long count = 0, remaining = 0;
    unsigned char *data = NULL;
    if (bridge->session_manager_value &&
        XGetWindowProperty(bridge->display, bridge->root, bridge->session_manager,
                           0, 4096, False, XA_STRING, &type, &format, &count,
                           &remaining, &data) == Success && type == XA_STRING &&
        format == 8 && remaining == 0 && data &&
        strlen(bridge->session_manager_value) == count &&
        memcmp(data, bridge->session_manager_value, count) == 0) {
        XDeleteProperty(bridge->display, bridge->root, bridge->session_manager);
    }
    if (data) XFree(data);
    free(bridge->session_manager_value);
    bridge->session_manager_value = NULL;
    XFlush(bridge->display);
}

int dtsession_wm_bridge_fd(DtsessionWMBridge *bridge) {
    return bridge ? ConnectionNumber(bridge->display) : -1;
}

int dtsession_wm_bridge_next_event(DtsessionWMBridge *bridge) {
    if (!bridge) return -1;
    while (XPending(bridge->display) > 0) {
        XEvent event;
        XNextEvent(bridge->display, &event);
        if (event.type != ClientMessage || event.xclient.window != bridge->session_window ||
            event.xclient.message_type != bridge->wm_protocol || event.xclient.format != 32)
            continue;
        Atom request = (Atom)event.xclient.data.l[0];
        if (request == bridge->wm_ready) return 1;
        if (request == bridge->wm_exit_session) return 2;
        if (request == bridge->wm_lock_display) return 3;
    }
    return 0;
}

int dtsession_wm_bridge_wait_ready(DtsessionWMBridge *bridge, int timeout_ms) {
    if (!bridge || timeout_ms < 0) return -1;
    int fd = ConnectionNumber(bridge->display);
    int remaining = timeout_ms;
    while (remaining > 0) {
        while (XPending(bridge->display) > 0) {
            XEvent event;
            XNextEvent(bridge->display, &event);
            if (event.type == ClientMessage && event.xclient.window == bridge->session_window &&
                event.xclient.message_type == bridge->wm_protocol &&
                event.xclient.format == 32 && (Atom)event.xclient.data.l[0] == bridge->wm_ready)
                return 1;
        }

        struct pollfd descriptor = { .fd = fd, .events = POLLIN, .revents = 0 };
        int status = poll(&descriptor, 1, remaining);
        if (status == 0) return 0;
        if (status < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (descriptor.revents & (POLLERR | POLLHUP | POLLNVAL)) return -1;
        /* Bound the timeout across spurious readable events. */
        remaining = remaining > 100 ? remaining - 100 : 1;
    }
    return 0;
}

void dtsession_wm_bridge_close(DtsessionWMBridge *bridge) {
    if (!bridge) return;
    if (bridge->display) {
        Atom actual_type = None;
        int actual_format = 0;
        unsigned long count = 0, remaining = 0;
        unsigned char *data = NULL;
        if (XGetWindowProperty(bridge->display, bridge->root, bridge->window_info,
                               0, 2, False, bridge->window_info, &actual_type,
                               &actual_format, &count, &remaining, &data) == Success &&
            actual_type == bridge->window_info && actual_format == 32 && count >= 2) {
            unsigned long *values = (unsigned long *)data;
            if (values[1] == bridge->session_window)
                XDeleteProperty(bridge->display, bridge->root, bridge->window_info);
        }
        if (data) XFree(data);
        dtsession_wm_bridge_clear_session_manager(bridge);
        XDestroyWindow(bridge->display, bridge->session_window);
        XCloseDisplay(bridge->display);
    }
    free(bridge->session_manager_value);
    free(bridge);
}
