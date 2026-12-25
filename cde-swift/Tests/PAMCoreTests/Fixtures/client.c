/* A PAM application in C. Usage: client CONFDIR SERVICE USER PASSWORD OPERATION...
 * Answers every prompt with PASSWORD (echo off) or the prompt itself and prints
 * one "operation=status" line per operation. */
#include <security/pam_appl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int converse(int count, const struct pam_message **messages, struct pam_response **responses, void *data)
{
    struct pam_response *out = calloc(count, sizeof *out);
    int i;
    for (i = 0; i < count; i++) {
        if (messages[i]->msg_style == PAM_PROMPT_ECHO_OFF) out[i].resp = strdup(data);
        else if (messages[i]->msg_style == PAM_PROMPT_ECHO_ON) out[i].resp = strdup(messages[i]->msg);
        else printf("message=%s\n", messages[i]->msg);
    }
    *responses = out;
    return PAM_SUCCESS;
}

int main(int argc, char **argv)
{
    struct pam_conv conversation = { converse, argv[4] };
    const void *token;
    pam_handle_t *pamh = NULL;
    int i, status = pam_start_confdir(argv[2], argv[3], &conversation, argv[1], &pamh);
    printf("start=%d\n", status);
    if (status != PAM_SUCCESS) return 1;
    printf("tty=%d\n", pam_set_item(pamh, PAM_TTY, ":0"));
    printf("secret=%d\n", pam_get_item(pamh, PAM_AUTHTOK, &token));
    for (i = 5; i < argc; i++) {
        if (strcmp(argv[i], "auth") == 0) status = pam_authenticate(pamh, 0);
        else if (strcmp(argv[i], "acct") == 0) status = pam_acct_mgmt(pamh, 0);
        else if (strcmp(argv[i], "cred") == 0) status = pam_setcred(pamh, PAM_ESTABLISH_CRED);
        else if (strcmp(argv[i], "open") == 0) status = pam_open_session(pamh, 0);
        else if (strcmp(argv[i], "close") == 0) status = pam_close_session(pamh, 0);
        else if (strcmp(argv[i], "passwd") == 0) status = pam_chauthtok(pamh, 0);
        printf("%s=%d %s\n", argv[i], status, pam_strerror(pamh, status));
    }
    {
        char **list = pam_getenvlist(pamh), **entry;
        for (entry = list; entry && *entry; entry++) { printf("env %s\n", *entry); free(*entry); }
        free(list);
    }
    printf("end=%d\n", pam_end(pamh, status));
    printf("after=%d\n", pam_authenticate(pamh, 0));
    return 0;
}
