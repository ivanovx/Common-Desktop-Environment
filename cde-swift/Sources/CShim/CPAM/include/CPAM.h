#ifndef CPAM_H
#define CPAM_H
#include "../../../Platform/CDEAuth/Include/security/pam_appl.h"
#include <grp.h>
#include <pwd.h>
#include <shadow.h>
#include <sys/auxv.h>
#include <sys/types.h>

/* pam_modutil.h */
struct pam_modutil_privs {
    gid_t *grplist;
    int number_of_groups;
    int allocated;
    gid_t old_gid;
    uid_t old_uid;
    int is_dropped;
};

void cpam_syslog(int priority, const char *text);
/* Whether the process-wide pam_* symbols are the ones of this library. */
int cpam_symbols_are_ours(void);

/* Swift side of the functions with variable arguments (PAMCABI.swift). */
void cpam_log(const pam_handle_t *, int priority, const char *text);
int cpam_prompt(pam_handle_t *, int style, char **response, const char *text);
#endif
