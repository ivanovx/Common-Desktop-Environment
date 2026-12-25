#include <stddef.h>
#include <X11/ICE/ICElib.h>

/* The ICE status enums are imported differently from one system's headers
   to another's: compare them in C. */
static inline int cde_ice_process_messages_ok(IceConn connection) {
    return IceProcessMessages(connection, NULL, NULL) == IceProcessMessagesSuccess;
}
