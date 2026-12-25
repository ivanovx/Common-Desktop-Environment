/* A PAM module in C, built by CABITests against the installed headers. Each
 * argument is one check; the module answers PAM_SUCCESS only if all pass. */
#include <security/pam_modules.h>
#include <stdlib.h>
#include <string.h>

static void cleanup(pam_handle_t *pamh, void *data, int status)
{
    if (status & PAM_DATA_REPLACE) *(int *)data = 1;
}

static int check(pam_handle_t *pamh, int flags, const char *what)
{
    const char *text = NULL;
    const void *item = NULL;
    char *answer = NULL;

    if (strcmp(what, "password") == 0)
        return pam_get_authtok(pamh, PAM_AUTHTOK, &text, NULL) == PAM_SUCCESS && strcmp(text, "secret") == 0;
    if (strcmp(what, "user") == 0)
        return pam_get_user(pamh, &text, NULL) == PAM_SUCCESS && strcmp(text, "ivan") == 0;
    if (strcmp(what, "item") == 0)
        return pam_set_item(pamh, PAM_RUSER, "remote") == PAM_SUCCESS
            && pam_get_item(pamh, PAM_RUSER, &item) == PAM_SUCCESS && strcmp(item, "remote") == 0
            && pam_get_item(pamh, 99, &item) == PAM_BAD_ITEM;
    if (strcmp(what, "env") == 0)
        return pam_putenv(pamh, "FROM_MODULE=yes") == PAM_SUCCESS && strcmp(pam_getenv(pamh, "FROM_MODULE"), "yes") == 0;
    if (strcmp(what, "prompt") == 0) {
        int ok = pam_prompt(pamh, PAM_PROMPT_ECHO_ON, &answer, "%s %d?", "number", 7) == PAM_SUCCESS
            && answer && strcmp(answer, "number 7?") == 0;
        free(answer);
        return ok;
    }
    if (strcmp(what, "syslog") == 0) { pam_syslog(pamh, 7, "test %s", "message"); return 1; }
    if (strcmp(what, "rows") == 0) {
        static char rows[PAM_MAX_NUM_MSG][PAM_MAX_MSG_SIZE];
        struct pam_response *responses = NULL;
        int ok;
        strcpy(rows[0], "first");
        strcpy(rows[1], "second");
        ok = __pam_get_input(pamh, PAM_PROMPT_ECHO_ON, 2, rows, NULL, &responses) == PAM_SUCCESS
            && strcmp(responses[0].resp, "first") == 0 && strcmp(responses[1].resp, "second") == 0;
        if (responses) __pam_free_resp(2, responses);
        return ok;
    }
    if (strcmp(what, "data") == 0) {
        static int value;
        return pam_set_data(pamh, "key", &value, cleanup) == PAM_SUCCESS
            && pam_get_data(pamh, "key", &item) == PAM_SUCCESS && item == &value
            && pam_set_data(pamh, "key", &value, cleanup) == PAM_SUCCESS && value == 1
            && pam_get_data(pamh, "other", &item) == PAM_NO_MODULE_DATA;
    }
    return 0;
}

int pam_sm_authenticate(pam_handle_t *pamh, int flags, int argc, const char **argv)
{
    int i;
    for (i = 0; i < argc; i++)
        if (!check(pamh, flags, argv[i])) return PAM_AUTH_ERR;
    return argv[argc] == NULL ? PAM_SUCCESS : PAM_SYSTEM_ERR;
}

int pam_sm_setcred(pam_handle_t *pamh, int flags, int argc, const char **argv)
{
    return flags == PAM_ESTABLISH_CRED ? PAM_SUCCESS : PAM_CRED_ERR;
}
