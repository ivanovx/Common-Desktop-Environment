#ifndef CDE_PAM_SWIFT_MODULES_H
#define CDE_PAM_SWIFT_MODULES_H
#include "pam_appl.h"
#include <stdarg.h>
#ifdef __cplusplus
extern "C" {
#endif

#define PAM_PRELIM_CHECK 0x4000
#define PAM_UPDATE_AUTHTOK 0x2000

int pam_set_data(pam_handle_t *, const char *, void *, void (*)(pam_handle_t *, void *, int));
int pam_get_data(const pam_handle_t *, const char *, const void **);
int pam_get_user(pam_handle_t *, const char **, const char *);
int pam_get_authtok(pam_handle_t *, int, const char **, const char *);
int pam_get_authtok_noverify(pam_handle_t *, const char **, const char *);
int pam_get_authtok_verify(pam_handle_t *, const char **, const char *);
void pam_syslog(const pam_handle_t *, int, const char *, ...) __attribute__((format(printf, 3, 4)));
void pam_vsyslog(const pam_handle_t *, int, const char *, va_list) __attribute__((format(printf, 3, 0)));
int pam_prompt(pam_handle_t *, int, char **, const char *, ...) __attribute__((format(printf, 4, 5)));
int pam_vprompt(pam_handle_t *, int, char **, const char *, va_list) __attribute__((format(printf, 4, 0)));
#define pam_error(h, ...) pam_prompt((h), PAM_ERROR_MSG, (char **)0, __VA_ARGS__)
#define pam_info(h, ...) pam_prompt((h), PAM_TEXT_INFO, (char **)0, __VA_ARGS__)

/* Entry points of a module. */
int pam_sm_authenticate(pam_handle_t *, int, int, const char **);
int pam_sm_setcred(pam_handle_t *, int, int, const char **);
int pam_sm_acct_mgmt(pam_handle_t *, int, int, const char **);
int pam_sm_open_session(pam_handle_t *, int, int, const char **);
int pam_sm_close_session(pam_handle_t *, int, int, const char **);
int pam_sm_chauthtok(pam_handle_t *, int, int, const char **);

/* Helpers of the CDE PAM modules (libs/pam). */
#define PAM_PROMPT 1
#define PAM_HANDLE 2
void __pam_free_resp(int, struct pam_response *);
int __pam_display_msg(pam_handle_t *, int, int, char [PAM_MAX_NUM_MSG][PAM_MAX_MSG_SIZE], void *);
int __pam_get_input(pam_handle_t *, int, int, char [PAM_MAX_NUM_MSG][PAM_MAX_MSG_SIZE], void *, struct pam_response **);
int __pam_get_authtok(pam_handle_t *, int, int, int, char *, char **);
char *__pam_get_i18n_msg(pam_handle_t *, char *, int, int, char *);

#ifdef __cplusplus
}
#endif
#endif
