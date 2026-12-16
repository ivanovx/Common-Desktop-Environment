#ifndef CDE_PAM_SWIFT_MODULES_H
#define CDE_PAM_SWIFT_MODULES_H
#include "pam_appl.h"
#define PAM_PRELIM_CHECK 1
#define PAM_UPDATE_AUTHTOK 2
#define PAM_REP_DEFAULT 0x0
#define PAM_REP_FILES 0x01
#define PAM_REP_NIS 0x02
#define PAM_REP_NISPLUS 0x04
#define PAM_OPWCMD 0x08
#define IS_FILES(x) (((x) & PAM_REP_FILES) == PAM_REP_FILES)
#define IS_NIS(x) (((x) & PAM_REP_NIS) == PAM_REP_NIS)
#define IS_NISPLUS(x) (((x) & PAM_REP_NISPLUS) == PAM_REP_NISPLUS)
#define IS_OPWCMD(x) (((x) & PAM_OPWCMD) == PAM_OPWCMD)
int pam_sm_authenticate(pam_handle_t *, int, int, const char **);
int pam_sm_setcred(pam_handle_t *, int, int, const char **);
int pam_sm_acct_mgmt(pam_handle_t *, int, int, const char **);
int pam_sm_open_session(pam_handle_t *, int, int, const char **);
int pam_sm_close_session(pam_handle_t *, int, int, const char **);
int pam_sm_chauthtok(pam_handle_t *, int, int, const char **);

#define PAM_PROMPT 1
#define PAM_HANDLE 2
void __pam_free_resp(int, struct pam_response *);
int __pam_display_msg(pam_handle_t *, int, int, char [PAM_MAX_NUM_MSG][PAM_MAX_MSG_SIZE], void *);
int __pam_get_input(pam_handle_t *, int, int, char [PAM_MAX_NUM_MSG][PAM_MAX_MSG_SIZE], void *, struct pam_response **);
int __pam_get_authtok(pam_handle_t *, int, int, int, char *, char **);
char *__pam_get_i18n_msg(pam_handle_t *, char *, int, int, char *);
#endif
