#include "CEXrm.h"
#include <X11/Xresource.h>
#include <string.h>

int CDEXrmLookup(const char *database, const char *name, const char *class_name,
                 char *output, size_t capacity) {
    if (!database || !name || !class_name || !output || capacity == 0) return 0;
    output[0] = '\0';
    XrmInitialize();
    XrmDatabase db = XrmGetStringDatabase(database);
    if (!db) return 0;
    XrmValue value = {0, NULL};
    char *type = NULL;
    Bool found = XrmGetResource(db, name, class_name, &type, &value);
    if (found && value.addr) {
        size_t length = value.size;
        if (length >= capacity) length = capacity - 1;
        memcpy(output, value.addr, length);
        output[length] = '\0';
    }
    XrmDestroyDatabase(db);
    return found ? 1 : 0;
}
