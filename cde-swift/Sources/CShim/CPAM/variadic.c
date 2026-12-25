/* Swift cannot define C functions with variable arguments, so these format the
 * text and hand it to PAMCABI.swift. dladdr() is not visible from Swift either. */
#define _GNU_SOURCE
#include "CPAM.h"
#include <dlfcn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <syslog.h>

void cpam_syslog(int priority, const char *text) { syslog(priority, "%s", text); }

int cpam_symbols_are_ours(void)
{
    static const char here;
    Dl_info item, own;
    void *symbol = dlsym(RTLD_DEFAULT, "pam_get_item");
    return symbol && dladdr(symbol, &item) && dladdr(&here, &own) && item.dli_fbase == own.dli_fbase;
}

void pam_vsyslog(const pam_handle_t *pamh, int priority, const char *format, va_list args)
{
    char *text;
    if (vasprintf(&text, format, args) < 0) return;
    cpam_log(pamh, priority, text);
    free(text);
}

void pam_syslog(const pam_handle_t *pamh, int priority, const char *format, ...)
{
    va_list args;
    va_start(args, format);
    pam_vsyslog(pamh, priority, format, args);
    va_end(args);
}

int pam_vprompt(pam_handle_t *pamh, int style, char **response, const char *format, va_list args)
{
    char *text;
    int status;
    if (response) *response = NULL;
    if (vasprintf(&text, format, args) < 0) return PAM_BUF_ERR;
    status = cpam_prompt(pamh, style, response, text);
    free(text);
    return status;
}

int pam_prompt(pam_handle_t *pamh, int style, char **response, const char *format, ...)
{
    va_list args;
    int status;
    va_start(args, format);
    status = pam_vprompt(pamh, style, response, format, args);
    va_end(args);
    return status;
}
