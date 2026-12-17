#ifndef DTWM_CSM_BRIDGE_H
#define DTWM_CSM_BRIDGE_H

#include <stddef.h>

typedef void (*DtwmSMEventCallback)(void *context, int event, void *connection);

enum {
    DTWM_SM_SAVE_YOURSELF = 1,
    DTWM_SM_DIE = 2,
    DTWM_SM_SAVE_COMPLETE = 3,
    DTWM_SM_SHUTDOWN_CANCELLED = 4
};

void *dtwm_sm_open(const char *previous_client_id,
                   DtwmSMEventCallback callback,
                   void *context,
                   char *error_buffer,
                   size_t error_buffer_size);
int dtwm_sm_connection_fd(void *connection);
const char *dtwm_sm_client_id(void *connection);
/* Returns 1 when libICE reports success, otherwise 0. */
int dtwm_sm_process_messages(void *connection);
void dtwm_sm_save_yourself_done(void *connection, int success);
void dtwm_sm_close(void *connection);

#endif
