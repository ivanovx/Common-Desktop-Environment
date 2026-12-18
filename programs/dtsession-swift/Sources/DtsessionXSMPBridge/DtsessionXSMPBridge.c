#include "include/DtsessionXSMPBridge.h"

#include <X11/Xlib.h>
#include <X11/ICE/ICEutil.h>
#include <X11/ICE/ICElib.h>
#include <X11/SM/SMlib.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define COOKIE_LENGTH 16
#define AUTH_RETRIES 10
#define AUTH_TIMEOUT 2
#define AUTH_DEADTIME 600L

typedef struct DtsessionClient DtsessionClient;
typedef struct DtsessionIceConnection DtsessionIceConnection;

struct DtsessionClient {
    struct DtsessionXSMPServer *server;
    SmsConn sms;
    IceConn ice;
    char *client_id;
    int active;
    int save_done;
    int phase2_requested;
    SmProp **properties;
    int property_count;
    DtsessionClient *next;
};

struct DtsessionIceConnection {
    IceConn ice;
    int fd;
    DtsessionIceConnection *next;
};

struct DtsessionXSMPServer {
    DtsessionXSMPCallback callback;
    void *context;
    int listener_count;
    IceListenObj *listeners;
    IceAuthDataEntry *auth_entries;
    int auth_count;
    char *network_ids;
    DtsessionClient *clients;
    DtsessionIceConnection *ice_connections;
    int save_in_progress;
    int save_type;
    int save_shutdown;
    int save_interact_style;
    int save_fast;
    int save_failed;
    int save_cancelled;
};

static void set_error(char *buffer, size_t size, const char *message) {
    if (!buffer || size == 0) return;
    snprintf(buffer, size, "%s", message ? message : "XSMP initialization failed");
}

static int same_auth_entry(const IceAuthFileEntry *file_entry,
                           const IceAuthDataEntry *data_entry) {
    return file_entry && data_entry && file_entry->protocol_name &&
        file_entry->network_id && file_entry->auth_name &&
        strcmp(file_entry->protocol_name, data_entry->protocol_name) == 0 &&
        strcmp(file_entry->network_id, data_entry->network_id) == 0 &&
        strcmp(file_entry->auth_name, data_entry->auth_name) == 0;
}

static int auth_entry_is_current(DtsessionXSMPServer *server,
                                 const IceAuthFileEntry *entry) {
    for (int i = 0; i < server->auth_count; ++i)
        if (same_auth_entry(entry, &server->auth_entries[i])) return 1;
    return 0;
}

static int write_auth_file(DtsessionXSMPServer *server, int restore) {
    const char *auth_path = IceAuthFileName();
    if (!auth_path) return 0;
    char *path = strdup(auth_path);
    if (!path) return 0;
    if (IceLockAuthFile(path, AUTH_RETRIES, AUTH_TIMEOUT, AUTH_DEADTIME) != IceAuthLockSuccess) {
        free(path);
        return 0;
    }

    FILE *input = fopen(path, "rb");
    IceAuthFileEntry **preserved = NULL;
    size_t preserved_count = 0;
    size_t preserved_capacity = 0;
    if (input) {
        IceAuthFileEntry *entry;
        while ((entry = IceReadAuthFileEntry(input)) != NULL) {
            if (auth_entry_is_current(server, entry)) {
                IceFreeAuthFileEntry(entry);
                continue;
            }
            if (preserved_count == preserved_capacity) {
                size_t capacity = preserved_capacity ? preserved_capacity * 2 : 16;
                IceAuthFileEntry **items = realloc(preserved, capacity * sizeof(*items));
                if (!items) {
                    IceFreeAuthFileEntry(entry);
                    fclose(input);
                    for (size_t i = 0; i < preserved_count; ++i) IceFreeAuthFileEntry(preserved[i]);
                    free(preserved);
                    IceUnlockAuthFile(path);
                    free(path);
                    return 0;
                }
                preserved = items;
                preserved_capacity = capacity;
            }
            preserved[preserved_count++] = entry;
        }
        fclose(input);
    }

    mode_t old_mask = umask(0077);
    FILE *output = fopen(path, "wb");
    int ok = output != NULL;
    if (output) {
        for (size_t i = 0; ok && i < preserved_count; ++i)
            ok = IceWriteAuthFileEntry(output, preserved[i]) != 0;
        if (!restore) {
            for (int i = 0; ok && i < server->auth_count; ++i) {
                IceAuthDataEntry *auth = &server->auth_entries[i];
                IceAuthFileEntry entry = {
                    .protocol_name = auth->protocol_name,
                    .protocol_data_length = 0,
                    .protocol_data = "",
                    .network_id = auth->network_id,
                    .auth_name = auth->auth_name,
                    .auth_data_length = auth->auth_data_length,
                    .auth_data = auth->auth_data
                };
                ok = IceWriteAuthFileEntry(output, &entry) != 0;
            }
        }
        if (fclose(output) != 0) ok = 0;
        if (chmod(path, S_IRUSR | S_IWUSR) != 0) ok = 0;
    }
    umask(old_mask);
    for (size_t i = 0; i < preserved_count; ++i) IceFreeAuthFileEntry(preserved[i]);
    free(preserved);
    IceUnlockAuthFile(path);
    free(path);
    return ok;
}

static Bool reject_host_based_auth(char *hostname) {
    (void)hostname;
    return False;
}

static int initialize_authentication(DtsessionXSMPServer *server) {
    server->auth_count = server->listener_count * 2;
    server->auth_entries = calloc((size_t)server->auth_count, sizeof(*server->auth_entries));
    if (!server->auth_entries) return 0;
    for (int i = 0; i < server->listener_count; ++i) {
        char *network_id = IceGetListenConnectionString(server->listeners[i]);
        if (!network_id) return 0;
        for (int protocol = 0; protocol < 2; ++protocol) {
            int index = i * 2 + protocol;
            IceAuthDataEntry *entry = &server->auth_entries[index];
            entry->network_id = strdup(network_id);
            entry->protocol_name = strdup(protocol == 0 ? "ICE" : "XSMP");
            entry->auth_name = strdup("MIT-MAGIC-COOKIE-1");
            entry->auth_data = IceGenerateMagicCookie(COOKIE_LENGTH);
            entry->auth_data_length = COOKIE_LENGTH;
            if (!entry->network_id || !entry->protocol_name || !entry->auth_name || !entry->auth_data) {
                free(network_id);
                return 0;
            }
        }
        IceSetHostBasedAuthProc(server->listeners[i], reject_host_based_auth);
        free(network_id);
    }
    if (!write_auth_file(server, 0)) return 0;
    IceSetPaAuthData(server->auth_count, server->auth_entries);
    return 1;
}

static void notify(DtsessionXSMPServer *server, int event, DtsessionClient *client,
                   const char *value, int first, int second, int third, int fourth) {
    if (server->callback)
        server->callback(server->context, event, client, value, first, second, third, fourth);
}

static void progress_save(DtsessionXSMPServer *server) {
    if (!server || !server->save_in_progress) return;
    int all_done = 1;
    int phase2_pending = 0;
    for (DtsessionClient *client = server->clients; client; client = client->next) {
        if (!client->active || client->save_done) continue;
        all_done = 0;
        if (!client->phase2_requested) return;
        phase2_pending = 1;
    }
    if (all_done) {
        int shutdown = server->save_shutdown && !server->save_cancelled;
        for (DtsessionClient *client = server->clients; client; client = client->next)
            if (client->active) SmsSaveComplete(client->sms);
        if (shutdown)
            for (DtsessionClient *client = server->clients; client; client = client->next)
                if (client->active) SmsDie(client->sms);
        server->save_in_progress = 0;
        notify(server, DTSESSION_XSMP_SAVE_DONE, NULL, NULL,
               server->save_failed ? 0 : 1, shutdown, 0, 0);
        return;
    }
    if (phase2_pending) {
        for (DtsessionClient *client = server->clients; client; client = client->next)
            if (client->active && !client->save_done && client->phase2_requested) {
                client->phase2_requested = 0;
                SmsSaveYourselfPhase2(client->sms);
            }
    }
}

static void free_client(DtsessionClient *client) {
    if (!client) return;
    free(client->client_id);
    for (int i = 0; i < client->property_count; ++i)
        if (client->properties[i]) SmFreeProperty(client->properties[i]);
    free(client->properties);
    free(client);
}

static SmProp *copy_property(const SmProp *property) {
    if (!property) return NULL;
    SmProp *copy = calloc(1, sizeof(*copy));
    if (!copy) return NULL;
    copy->name = strdup(property->name ? property->name : "");
    copy->type = strdup(property->type ? property->type : "");
    copy->num_vals = property->num_vals;
    if (!copy->name || !copy->type) { SmFreeProperty(copy); return NULL; }
    if (copy->num_vals > 0) {
        copy->vals = calloc((size_t)copy->num_vals, sizeof(*copy->vals));
        if (!copy->vals) { SmFreeProperty(copy); return NULL; }
        for (int i = 0; i < copy->num_vals; ++i) {
            copy->vals[i].length = property->vals[i].length;
            size_t length = (size_t)property->vals[i].length;
            copy->vals[i].value = malloc(length ? length : 1);
            if (!copy->vals[i].value) { SmFreeProperty(copy); return NULL; }
            if (length) memcpy(copy->vals[i].value, property->vals[i].value, length);
        }
    }
    return copy;
}

static void save_yourself_request(SmsConn sms, SmPointer manager_data, int save_type,
                                 Bool shutdown, int interact_style, Bool fast, Bool global) {
    DtsessionClient *client = manager_data;
    if (!client || !client->server) return;
    notify(client->server, DTSESSION_XSMP_SAVE_REQUEST, client, NULL,
           save_type, shutdown, interact_style, (fast ? 1 : 0) | (global ? 2 : 0));
    if (!global) SmsSaveYourself(sms, save_type, shutdown, interact_style, fast);
    else dtsession_xsmp_start_save(client->server, save_type, shutdown, interact_style, fast);
}

static void save_phase2_request(SmsConn sms, SmPointer manager_data) {
    DtsessionClient *client = manager_data;
    if (!client || !client->server) return;
    notify(client->server, DTSESSION_XSMP_PHASE2_REQUEST, client, NULL, 0, 0, 0, 0);
    if (client->server->save_in_progress) {
        client->phase2_requested = 1;
        progress_save(client->server);
    } else {
        SmsSaveYourselfPhase2(sms);
    }
}

static void save_done(SmsConn sms, SmPointer manager_data, Bool success) {
    DtsessionClient *client = manager_data;
    if (!client || !client->server) return;
    notify(client->server, DTSESSION_XSMP_SAVE_DONE, client, NULL, success ? 1 : 0, 0, 0, 0);
    if (!client->server->save_in_progress) {
        SmsSaveComplete(sms);
        return;
    }
    client->save_done = 1;
    if (!success) client->server->save_failed = 1;
    progress_save(client->server);
}

static void interact_request(SmsConn sms, SmPointer manager_data, int dialog_type) {
    (void)sms;
    DtsessionClient *client = manager_data;
    if (client && client->server)
        notify(client->server, DTSESSION_XSMP_INTERACT_REQUEST, client, NULL,
               dialog_type, 0, 0, 0);
}

static void interact_done(SmsConn sms, SmPointer manager_data, Bool cancel_shutdown) {
    (void)sms;
    DtsessionClient *client = manager_data;
    if (client && client->server)
        notify(client->server, DTSESSION_XSMP_INTERACT_DONE, client, NULL,
               cancel_shutdown ? 1 : 0, 0, 0, 0);
    if (client && client->server && cancel_shutdown && client->server->save_in_progress &&
        client->server->save_shutdown) {
        DtsessionXSMPServer *server = client->server;
        for (DtsessionClient *current = server->clients; current; current = current->next)
            if (current->active) SmsShutdownCancelled(current->sms);
        server->save_cancelled = 1;
        server->save_in_progress = 0;
        notify(server, DTSESSION_XSMP_SHUTDOWN_CANCELLED, client, NULL, 0, 0, 0, 0);
    }
}

static void close_connection(SmsConn sms, SmPointer manager_data, int count,
                             char **reasons) {
    DtsessionClient *client = manager_data;
    if (!client || !client->server) return;
    DtsessionXSMPServer *server = client->server;
    int fd = client->ice ? IceConnectionNumber(client->ice) : -1;
    DtsessionClient **link = &server->clients;
    while (*link && *link != client) link = &(*link)->next;
    if (*link) *link = client->next;
    notify(server, DTSESSION_XSMP_CLOSED, client, NULL, fd, count, 0, 0);
    if (server->save_in_progress) client->save_done = 1;
    SmsCleanUp(sms);
    if (client->ice) {
        for (DtsessionIceConnection *connection = server->ice_connections;
             connection; connection = connection->next)
            if (connection->ice == client->ice) connection->ice = NULL;
        IceSetShutdownNegotiation(client->ice, False);
        IceCloseConnection(client->ice);
    }
    free_client(client);
    progress_save(server);
    if (count > 0) SmFreeReasons(count, reasons);
}

static Status register_client(SmsConn sms, SmPointer manager_data, char *previous_id) {
    DtsessionClient *client = manager_data;
    if (!client || !client->server) return False;
    const char *selected_id = previous_id;
    char *generated_id = NULL;
    if (!selected_id || !*selected_id) {
        generated_id = SmsGenerateClientID(sms);
        selected_id = generated_id;
    }
    if (!selected_id || !*selected_id) { free(generated_id); return False; }
    for (DtsessionClient *other = client->server->clients; other; other = other->next) {
        if (other != client && other->active && other->client_id &&
            strcmp(other->client_id, selected_id) == 0) {
            free(generated_id);
            return False;
        }
    }
    free(client->client_id);
    client->client_id = strdup(selected_id);
    if (!client->client_id) { free(generated_id); return False; }
    client->active = 1;
    SmsRegisterClientReply(sms, client->client_id);
    notify(client->server, DTSESSION_XSMP_REGISTERED, client, client->client_id,
           previous_id != NULL, 0, 0, 0);
    free(generated_id);
    if (previous_id) free(previous_id);
    else {
        SmsSaveYourself(sms, SmSaveLocal, False, SmInteractStyleNone, False);
    }
    return True;
}

static void set_properties(SmsConn sms, SmPointer manager_data, int count, SmProp **properties) {
    (void)sms;
    DtsessionClient *client = manager_data;
    if (!client || !client->server) {
        for (int i = 0; i < count; ++i) SmFreeProperty(properties[i]);
        free(properties);
        return;
    }
    for (int i = 0; i < count; ++i) {
        SmProp *copy = copy_property(properties[i]);
        SmFreeProperty(properties[i]);
        if (!copy) continue;
        int found = -1;
        for (int j = 0; j < client->property_count; ++j)
            if (strcmp(client->properties[j]->name, copy->name) == 0) { found = j; break; }
        if (found >= 0) {
            SmFreeProperty(client->properties[found]);
            client->properties[found] = copy;
        } else {
            SmProp **items = realloc(client->properties,
                (size_t)(client->property_count + 1) * sizeof(*items));
            if (!items) { SmFreeProperty(copy); continue; }
            client->properties = items;
            client->properties[client->property_count++] = copy;
        }
    }
    notify(client->server, DTSESSION_XSMP_PROPERTIES_CHANGED, client, NULL,
           client->property_count, 0, 0, 0);
    free(properties);
}

static void delete_properties(SmsConn sms, SmPointer manager_data, int count, char **names) {
    (void)sms;
    DtsessionClient *client = manager_data;
    if (client) {
        for (int i = 0; i < count; ++i) {
            for (int j = 0; j < client->property_count; ++j) {
                if (strcmp(client->properties[j]->name, names[i]) != 0) continue;
                SmFreeProperty(client->properties[j]);
                memmove(&client->properties[j], &client->properties[j + 1],
                    (size_t)(client->property_count - j - 1) * sizeof(*client->properties));
                client->property_count--;
                break;
            }
            free(names[i]);
        }
        if (client->server)
            notify(client->server, DTSESSION_XSMP_PROPERTIES_CHANGED, client, NULL,
                   client->property_count, 0, 0, 0);
    } else {
        for (int i = 0; i < count; ++i) free(names[i]);
    }
    free(names);
}

static void get_properties(SmsConn sms, SmPointer manager_data) {
    DtsessionClient *client = manager_data;
    if (!client || client->property_count == 0) {
        SmsReturnProperties(sms, 0, NULL);
        return;
    }
    SmProp **properties = calloc((size_t)client->property_count, sizeof(*properties));
    if (!properties) { SmsReturnProperties(sms, 0, NULL); return; }
    int count = 0;
    for (; count < client->property_count; ++count) {
        properties[count] = copy_property(client->properties[count]);
        if (!properties[count]) break;
    }
    if (count != client->property_count) {
        for (int i = 0; i < count; ++i) SmFreeProperty(properties[i]);
        free(properties);
        SmsReturnProperties(sms, 0, NULL);
        return;
    }
    SmsReturnProperties(sms, count, properties);
    for (int i = 0; i < count; ++i) SmFreeProperty(properties[i]);
    free(properties);
}

static Status new_client(SmsConn sms, SmPointer manager_data, unsigned long *mask_return,
                         SmsCallbacks *callbacks_return, char **failure_reason_return) {
    DtsessionXSMPServer *server = manager_data;
    DtsessionClient *client = calloc(1, sizeof(*client));
    if (!client) {
        if (failure_reason_return) *failure_reason_return = strdup("out of memory");
        return False;
    }
    client->server = server;
    client->sms = sms;
    client->ice = SmsGetIceConnection(sms);
    client->next = server->clients;
    server->clients = client;
    *mask_return = 0;

#define INSTALL_CALLBACK(mask, member, function) do { \
    *mask_return |= (mask); \
    callbacks_return->member.callback = function; \
    callbacks_return->member.manager_data = client; \
} while (0)
    INSTALL_CALLBACK(SmsRegisterClientProcMask, register_client, register_client);
    INSTALL_CALLBACK(SmsSaveYourselfRequestProcMask, save_yourself_request, save_yourself_request);
    INSTALL_CALLBACK(SmsSaveYourselfP2RequestProcMask, save_yourself_phase2_request,
                     save_phase2_request);
    INSTALL_CALLBACK(SmsSaveYourselfDoneProcMask, save_yourself_done, save_done);
    INSTALL_CALLBACK(SmsInteractRequestProcMask, interact_request, interact_request);
    INSTALL_CALLBACK(SmsInteractDoneProcMask, interact_done, interact_done);
    INSTALL_CALLBACK(SmsCloseConnectionProcMask, close_connection, close_connection);
    INSTALL_CALLBACK(SmsSetPropertiesProcMask, set_properties, set_properties);
    INSTALL_CALLBACK(SmsDeletePropertiesProcMask, delete_properties, delete_properties);
    INSTALL_CALLBACK(SmsGetPropertiesProcMask, get_properties, get_properties);
#undef INSTALL_CALLBACK
    notify(server, DTSESSION_XSMP_ACCEPTED, client, NULL, client->ice
        ? IceConnectionNumber(client->ice) : -1, 0, 0, 0);
    return True;
}

/* libICE's default IO error handler calls exit(): one client that drops its
 * connection would take the whole session down. As in C dtsession
 * (InstallIOErrorHandler in SmXSMP.c), chain to a previous non-default
 * handler only; the broken connection itself is closed when
 * IceProcessMessages returns IceProcessMessagesIOError. */
static IceIOErrorHandler previous_io_error_handler;

static void io_error_handler(IceConn ice) {
    if (previous_io_error_handler) previous_io_error_handler(ice);
}

static void install_io_error_handler(void) {
    static int installed;
    if (installed) return;
    installed = 1;
    previous_io_error_handler = IceSetIOErrorHandler(NULL);
    IceIOErrorHandler default_handler = IceSetIOErrorHandler(io_error_handler);
    if (previous_io_error_handler == default_handler) previous_io_error_handler = NULL;
}

DtsessionXSMPServer *dtsession_xsmp_open(DtsessionXSMPCallback callback, void *context,
                                         char *network_ids, size_t network_ids_size,
                                         char *error_buffer, size_t error_buffer_size) {
    install_io_error_handler();
    DtsessionXSMPServer *server = calloc(1, sizeof(*server));
    if (!server) { set_error(error_buffer, error_buffer_size, "out of memory"); return NULL; }
    server->callback = callback;
    server->context = context;
    char error[256] = {0};
    if (!SmsInitialize("CDE", "2.5.0-swift", new_client, server, reject_host_based_auth,
                       sizeof(error), error)) {
        set_error(error_buffer, error_buffer_size, error);
        free(server);
        return NULL;
    }
    if (!IceListenForConnections(&server->listener_count, &server->listeners,
                                 sizeof(error), error)) {
        set_error(error_buffer, error_buffer_size, error);
        if (server->listeners)
            IceFreeListenObjs(server->listener_count, server->listeners);
        free(server);
        return NULL;
    }
    if (!initialize_authentication(server)) {
        set_error(error_buffer, error_buffer_size, "could not install ICE/XSMP MIT-MAGIC-COOKIE authentication");
        dtsession_xsmp_close(server);
        return NULL;
    }
    server->network_ids = IceComposeNetworkIdList(server->listener_count, server->listeners);
    if (!server->network_ids) {
        set_error(error_buffer, error_buffer_size, "could not compose ICE network IDs");
        dtsession_xsmp_close(server);
        return NULL;
    }
    if (network_ids && network_ids_size) snprintf(network_ids, network_ids_size, "%s", server->network_ids);
    return server;
}

int dtsession_xsmp_listener_count(DtsessionXSMPServer *server) {
    return server ? server->listener_count : 0;
}

int dtsession_xsmp_listener_fd(DtsessionXSMPServer *server, int index) {
    if (!server || index < 0 || index >= server->listener_count) return -1;
    return IceGetListenConnectionNumber(server->listeners[index]);
}

int dtsession_xsmp_accept(DtsessionXSMPServer *server, int listener_fd) {
    if (!server) return -1;
    for (int i = 0; i < server->listener_count; ++i) {
        if (IceGetListenConnectionNumber(server->listeners[i]) != listener_fd) continue;
        IceAcceptStatus status;
        IceConn ice = IceAcceptConnection(server->listeners[i], &status);
        if (!ice || status != IceAcceptSuccess) return -1;
        DtsessionIceConnection *connection = calloc(1, sizeof(*connection));
        if (!connection) { IceCloseConnection(ice); return -1; }
        connection->ice = ice;
        connection->fd = IceConnectionNumber(ice);
        connection->next = server->ice_connections;
        server->ice_connections = connection;
        return connection->fd;
    }
    return -1;
}

int dtsession_xsmp_process(DtsessionXSMPServer *server, int connection_fd) {
    if (!server) return 0;
    DtsessionIceConnection **link = &server->ice_connections;
    while (*link && (*link)->fd != connection_fd) link = &(*link)->next;
    if (!*link) return 0;
    IceConn ice = (*link)->ice;
    if (!ice) {
        DtsessionIceConnection *closed = *link;
        *link = closed->next;
        free(closed);
        return 0;
    }
    IceProcessMessagesStatus status = IceProcessMessages(ice, NULL, NULL);
    link = &server->ice_connections;
    while (*link && (*link)->fd != connection_fd) link = &(*link)->next;
    if (!*link) return 0;
    if (status == IceProcessMessagesSuccess && (*link)->ice) return 1;
    DtsessionIceConnection *closed = *link;
    *link = closed->next;
    if (closed->ice) {
        IceConn failed_ice = closed->ice;
        closed->ice = NULL;
        DtsessionClient *client = server->clients;
        while (client) {
            DtsessionClient *next = client->next;
            if (client->ice == failed_ice) {
                client->active = 0;
                client->ice = NULL;
                if (client->sms) SmsCleanUp(client->sms);
                client->sms = NULL;
                client->save_done = 1;
                notify(server, DTSESSION_XSMP_CLOSED, client, NULL, connection_fd, 0, 0, 0);
            }
            client = next;
        }
        IceCloseConnection(failed_ice);
        progress_save(server);
    }
    free(closed);
    return 0;
}

int dtsession_xsmp_start_save(DtsessionXSMPServer *server, int save_type,
                              int shutdown, int interact_style, int fast) {
    if (!server) return 0;
    if (server->save_in_progress) {
        if (shutdown) {
            server->save_shutdown = 1;
            return 1;
        }
        return 0;
    }
    server->save_in_progress = 1;
    server->save_type = save_type;
    server->save_shutdown = shutdown;
    server->save_interact_style = interact_style;
    server->save_fast = fast;
    server->save_failed = 0;
    server->save_cancelled = 0;
    int clients = 0;
    for (DtsessionClient *client = server->clients; client; client = client->next) {
        if (!client->active) continue;
        client->save_done = 0;
        client->phase2_requested = 0;
        SmsSaveYourself(client->sms, save_type, shutdown, interact_style, fast);
        clients++;
    }
    if (!clients) server->save_in_progress = 0;
    return 1;
}

void dtsession_xsmp_interact(DtsessionXSMPServer *server, void *opaque_client) {
    DtsessionClient *client = opaque_client;
    if (server && client && client->server == server && client->active) SmsInteract(client->sms);
}

void dtsession_xsmp_die(DtsessionXSMPServer *server) {
    if (!server) return;
    for (DtsessionClient *client = server->clients; client; client = client->next)
        if (client->active) SmsDie(client->sms);
}

int dtsession_xsmp_client_count(DtsessionXSMPServer *server) {
    int count = 0;
    if (server) for (DtsessionClient *client = server->clients; client; client = client->next)
        if (client->active) count++;
    return count;
}

static DtsessionClient *active_client_at(DtsessionXSMPServer *server, int index) {
    if (!server || index < 0) return NULL;
    for (DtsessionClient *client = server->clients; client; client = client->next) {
        if (!client->active) continue;
        if (index-- == 0) return client;
    }
    return NULL;
}

static int copy_text(char *destination, size_t capacity, const char *source) {
    if (!destination || capacity == 0) return 0;
    snprintf(destination, capacity, "%s", source ? source : "");
    return 1;
}

int dtsession_xsmp_client_info(DtsessionXSMPServer *server, int client_index,
                               char *client_id, size_t client_id_size,
                               char *client_host, size_t client_host_size,
                               int *property_count) {
    DtsessionClient *client = active_client_at(server, client_index);
    if (!client || !copy_text(client_id, client_id_size, client->client_id)) return 0;
    const char *host = client->sms ? SmsClientHostName(client->sms) : "";
    if (!copy_text(client_host, client_host_size, host)) return 0;
    if (property_count) *property_count = client->property_count;
    return 1;
}

int dtsession_xsmp_property_info(DtsessionXSMPServer *server, int client_index,
                                 int property_index, char *name, size_t name_size,
                                 char *type, size_t type_size, int *value_count) {
    DtsessionClient *client = active_client_at(server, client_index);
    if (!client || property_index < 0 || property_index >= client->property_count) return 0;
    SmProp *property = client->properties[property_index];
    if (!property || !copy_text(name, name_size, property->name) ||
        !copy_text(type, type_size, property->type)) return 0;
    if (value_count) *value_count = property->num_vals;
    return 1;
}

int dtsession_xsmp_property_value(DtsessionXSMPServer *server, int client_index,
                                  int property_index, int value_index,
                                  void *value, size_t value_size, size_t *value_length) {
    DtsessionClient *client = active_client_at(server, client_index);
    if (!client || property_index < 0 || property_index >= client->property_count) return 0;
    SmProp *property = client->properties[property_index];
    if (!property || value_index < 0 || value_index >= property->num_vals) return 0;
    size_t length = (size_t)property->vals[value_index].length;
    if (value_length) *value_length = length;
    if (!value) return 1;
    if (length > value_size) return 0;
    if (length) memcpy(value, property->vals[value_index].value, length);
    return 1;
}

void dtsession_xsmp_close(DtsessionXSMPServer *server) {
    if (!server) return;
    while (server->clients) {
        DtsessionClient *client = server->clients;
        server->clients = client->next;
        if (client->sms) SmsCleanUp(client->sms);
        if (client->ice) {
            for (DtsessionIceConnection *connection = server->ice_connections;
                 connection; connection = connection->next)
                if (connection->ice == client->ice) connection->ice = NULL;
            IceSetShutdownNegotiation(client->ice, False);
            IceCloseConnection(client->ice);
        }
        free_client(client);
    }
    while (server->ice_connections) {
        DtsessionIceConnection *connection = server->ice_connections;
        server->ice_connections = connection->next;
        if (connection->ice) IceCloseConnection(connection->ice);
        free(connection);
    }
    if (server->listeners) IceFreeListenObjs(server->listener_count, server->listeners);
    if (server->auth_entries) {
        (void)write_auth_file(server, 1);
        IceSetPaAuthData(0, NULL);
        for (int i = 0; i < server->auth_count; ++i) {
            free(server->auth_entries[i].network_id);
            free(server->auth_entries[i].protocol_name);
            free(server->auth_entries[i].auth_name);
            free(server->auth_entries[i].auth_data);
        }
        free(server->auth_entries);
    }
    free(server->network_ids);
    free(server);
}
