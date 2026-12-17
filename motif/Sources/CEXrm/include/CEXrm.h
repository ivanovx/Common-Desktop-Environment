#ifndef CDE_CEXRM_H
#define CDE_CEXRM_H

#include <stddef.h>

int CDEXrmLookup(const char *database, const char *name, const char *class_name,
                 char *value, size_t value_capacity);

#endif
