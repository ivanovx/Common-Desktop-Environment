#ifndef CDE_PAM_SWIFT_MODULES_H
#define CDE_PAM_SWIFT_MODULES_H
#include "pam_appl.h"
#define PAM_PRELIM_CHECK 1
#define PAM_UPDATE_AUTHTOK 2
int pam_sm_authenticate(pam_handle_t *, int, int, const char **);
int pam_sm_setcred(pam_handle_t *, int, int, const char **);
int pam_sm_acct_mgmt(pam_handle_t *, int, int, const char **);
int pam_sm_open_session(pam_handle_t *, int, int, const char **);
int pam_sm_close_session(pam_handle_t *, int, int, const char **);
int pam_sm_chauthtok(pam_handle_t *, int, int, const char **);
#endif
