#include <stddef.h>
#include <X11/Xlib.h>
#include <X11/ICE/ICEutil.h>
#include <X11/ICE/ICElib.h>

/* The ICE status enums are imported differently from one system's headers
   to another's: compare them in C. */
static inline IceConn dtsession_ice_accept(IceListenObj listener) {
    IceAcceptStatus status;
    IceConn connection = IceAcceptConnection(listener, &status);
    return status == IceAcceptSuccess ? connection : NULL;
}

static inline int dtsession_ice_process_messages_ok(IceConn connection) {
    return IceProcessMessages(connection, NULL, NULL) == IceProcessMessagesSuccess;
}

static inline int dtsession_ice_lock_auth_file(const char *path) {
    return IceLockAuthFile(path, 10, 2, 600) == IceAuthLockSuccess;
}
