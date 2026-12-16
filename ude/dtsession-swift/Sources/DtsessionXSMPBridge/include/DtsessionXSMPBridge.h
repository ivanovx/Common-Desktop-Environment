#ifndef DTSESSION_XSMP_BRIDGE_H
#define DTSESSION_XSMP_BRIDGE_H

#include <stddef.h>

typedef void (*DtsessionXSMPCallback)(void *context, int event, void *client,
                                      const char *value, int first, int second,
                                      int third, int fourth);

enum {
    DTSESSION_XSMP_ACCEPTED = 1,
    DTSESSION_XSMP_REGISTERED = 2,
    DTSESSION_XSMP_SAVE_REQUEST = 3,
    DTSESSION_XSMP_SAVE_DONE = 4,
    DTSESSION_XSMP_PHASE2_REQUEST = 5,
    DTSESSION_XSMP_INTERACT_REQUEST = 6,
    DTSESSION_XSMP_INTERACT_DONE = 7,
    DTSESSION_XSMP_CLOSED = 8,
    DTSESSION_XSMP_PROPERTIES_CHANGED = 9,
    DTSESSION_XSMP_SHUTDOWN_CANCELLED = 10
};

typedef struct DtsessionXSMPServer DtsessionXSMPServer;

DtsessionXSMPServer *dtsession_xsmp_open(DtsessionXSMPCallback callback,
                                         void *context,
                                         char *network_ids,
                                         size_t network_ids_size,
                                         char *error_buffer,
                                         size_t error_buffer_size);
int dtsession_xsmp_listener_count(DtsessionXSMPServer *server);
int dtsession_xsmp_listener_fd(DtsessionXSMPServer *server, int index);
int dtsession_xsmp_accept(DtsessionXSMPServer *server, int listener_fd);
int dtsession_xsmp_process(DtsessionXSMPServer *server, int connection_fd);
int dtsession_xsmp_start_save(DtsessionXSMPServer *server, int save_type,
                              int shutdown, int interact_style, int fast);
void dtsession_xsmp_interact(DtsessionXSMPServer *server, void *client);
void dtsession_xsmp_die(DtsessionXSMPServer *server);
int dtsession_xsmp_client_count(DtsessionXSMPServer *server);
int dtsession_xsmp_client_info(DtsessionXSMPServer *server, int client_index,
                               char *client_id, size_t client_id_size,
                               char *client_host, size_t client_host_size,
                               int *property_count);
int dtsession_xsmp_property_info(DtsessionXSMPServer *server, int client_index,
                                 int property_index, char *name, size_t name_size,
                                 char *type, size_t type_size, int *value_count);
int dtsession_xsmp_property_value(DtsessionXSMPServer *server, int client_index,
                                  int property_index, int value_index,
                                  void *value, size_t value_size, size_t *value_length);
void dtsession_xsmp_close(DtsessionXSMPServer *server);

#endif
