#ifndef CPAM_H
#define CPAM_H
#include "../../../Platform/CDEAuth/Include/security/pam_appl.h"
#include <grp.h>
#include <pwd.h>
#include <sys/types.h>
#if defined(__linux__)
#include <shadow.h>
#include <sys/auxv.h>
#else
/* The BSDs have no shadow file: the password hash and its dates are in
   master.passwd, which getpwnam(3) reads for root. These give the PAM
   modules the shadow(3) view of it. */
#include <errno.h>
#include <stddef.h>
#include <string.h>
#include <unistd.h>

struct spwd {
    char *sp_namp;
    char *sp_pwdp;
    long sp_lstchg;     /* days since 1970, -1 when not set */
    long sp_min;
    long sp_max;
    long sp_warn;
    long sp_inact;
    long sp_expire;
    unsigned long sp_flag;
};

static inline void cpam_fill_spwd(struct spwd *sp, const struct passwd *pw) {
    sp->sp_namp = pw->pw_name;
    sp->sp_pwdp = pw->pw_passwd;
    /* pw_change is when the password must be changed (seconds), not when
       it was: it has no shadow field of its own. */
    sp->sp_lstchg = -1;
    sp->sp_min = -1;
    sp->sp_max = -1;
    sp->sp_warn = -1;
    sp->sp_inact = -1;
    sp->sp_expire = pw->pw_expire > 0 ? (long)(pw->pw_expire / 86400) : -1;
    sp->sp_flag = 0;
}

static inline struct spwd *getspnam(const char *name) {
    static struct spwd entry;
    struct passwd *pw = getpwnam(name);
    if (pw == NULL) return NULL;
    cpam_fill_spwd(&entry, pw);
    return &entry;
}

static inline int getspnam_r(const char *name, struct spwd *sp, char *buffer, size_t size,
                             struct spwd **result) {
    struct passwd pw, *found = NULL;
    int error = getpwnam_r(name, &pw, buffer, size, &found);
    *result = NULL;
    if (error != 0) return error;
    if (found == NULL) return ENOENT;
    cpam_fill_spwd(sp, &pw);
    *result = sp;
    return 0;
}

/* pw(8) and passwd(1) lock master.passwd themselves. */
static inline int lckpwdf(void) { return 0; }
static inline int ulckpwdf(void) { return 0; }
#endif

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
