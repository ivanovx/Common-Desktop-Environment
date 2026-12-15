#include "CSMBridge.h"
#include <X11/SM/SMlib.h>
#include <X11/ICE/ICElib.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    DtwmSMEventCallback callback;
    void *context;
    void *connection;
} DtwmSMContext;

typedef struct {
    SmcConn connection;
    DtwmSMContext *context;
    char *client_id;
} DtwmSMHandle;

static void save_yourself(SmcConn connection, SmPointer data, int save_type,
                          Bool shutdown, int interact_style, Bool fast) {
    (void)connection; (void)save_type; (void)shutdown;
    (void)interact_style; (void)fast;
    DtwmSMContext *context = (DtwmSMContext *)data;
    if (context && context->callback)
        context->callback(context->context, DTWM_SM_SAVE_YOURSELF, context->connection);
}

static void die(SmcConn connection, SmPointer data) {
    (void)connection;
    DtwmSMContext *context = (DtwmSMContext *)data;
    if (context && context->callback)
        context->callback(context->context, DTWM_SM_DIE, context->connection);
}

static void save_complete(SmcConn connection, SmPointer data) {
    (void)connection;
    DtwmSMContext *context = (DtwmSMContext *)data;
    if (context && context->callback)
        context->callback(context->context, DTWM_SM_SAVE_COMPLETE, context->connection);
}

static void shutdown_cancelled(SmcConn connection, SmPointer data) {
    (void)connection;
    DtwmSMContext *context = (DtwmSMContext *)data;
    if (context && context->callback)
        context->callback(context->context, DTWM_SM_SHUTDOWN_CANCELLED, context->connection);
}

void *dtwm_sm_open(const char *previous_client_id,
                   DtwmSMEventCallback callback,
                   void *opaque_context,
                   char *error_buffer,
                   size_t error_buffer_size) {
    DtwmSMHandle *handle = calloc(1, sizeof(*handle));
    DtwmSMContext *context = calloc(1, sizeof(*context));
    if (!context || !handle) { free(context); free(handle); return NULL; }
    context->callback = callback;
    context->context = opaque_context;

    SmcCallbacks callbacks;
    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.save_yourself.callback = save_yourself;
    callbacks.save_yourself.client_data = (SmPointer)context;
    callbacks.die.callback = die;
    callbacks.die.client_data = (SmPointer)context;
    callbacks.save_complete.callback = save_complete;
    callbacks.save_complete.client_data = (SmPointer)context;
    callbacks.shutdown_cancelled.callback = shutdown_cancelled;
    callbacks.shutdown_cancelled.client_data = (SmPointer)context;

    int mask = SmcSaveYourselfProcMask | SmcDieProcMask |
               SmcSaveCompleteProcMask | SmcShutdownCancelledProcMask;
    char *client_id = NULL;
    char local_error[256] = {0};
    SmcConn connection = SmcOpenConnection(NULL, context, SmProtoMajor,
        SmProtoMinor, mask, &callbacks,
        (char *)previous_client_id, &client_id, sizeof(local_error), local_error);
    if (!connection) {
        if (error_buffer && error_buffer_size) {
            strncpy(error_buffer, local_error, error_buffer_size - 1);
            error_buffer[error_buffer_size - 1] = '\0';
        }
        free(context);
        free(handle);
        return NULL;
    }
    handle->connection = connection;
    handle->context = context;
    handle->client_id = client_id;
    context->connection = handle;
    return handle;
}

int dtwm_sm_connection_fd(void *connection) {
    if (!connection) return -1;
    DtwmSMHandle *handle = (DtwmSMHandle *)connection;
    IceConn ice = SmcGetIceConnection(handle->connection);
    return ice ? IceConnectionNumber(ice) : -1;
}

const char *dtwm_sm_client_id(void *connection) {
    return connection ? ((DtwmSMHandle *)connection)->client_id : NULL;
}

int dtwm_sm_process_messages(void *connection) {
    if (!connection) return IceProcessMessagesIOError;
    DtwmSMHandle *handle = (DtwmSMHandle *)connection;
    IceConn ice = SmcGetIceConnection(handle->connection);
    if (!ice) return IceProcessMessagesIOError;
    return (int)IceProcessMessages(ice, NULL, NULL);
}

void dtwm_sm_save_yourself_done(void *connection, int success) {
    if (connection) SmcSaveYourselfDone(((DtwmSMHandle *)connection)->connection,
                                        success ? True : False);
}

void dtwm_sm_close(void *connection) {
    if (!connection) return;
    DtwmSMHandle *handle = (DtwmSMHandle *)connection;
    SmcCloseConnection(handle->connection, 0, NULL);
    free(handle->client_id);
    free(handle->context);
    free(handle);
}
