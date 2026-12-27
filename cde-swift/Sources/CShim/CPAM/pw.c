/* Runs pw(8) of FreeBSD, which owns master.passwd and its databases. */
#include "CPAM.h"
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int write_all(int fd, const char *text, size_t size) {
    while (size > 0) {
        ssize_t count = write(fd, text, size);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return -1;
        text += count;
        size -= (size_t)count;
    }
    return 0;
}

int cpam_store_with_pw(const char *program, const char *name, const char *change, const char *hash) {
    char *const arguments[] = {(char *)program, "usermod", "-n", (char *)name, "-H", "0", "-p", (char *)change, NULL};
    char *const environment[] = {"PATH=/sbin:/bin:/usr/sbin:/usr/bin", NULL};
    posix_spawn_file_actions_t actions;
    int ends[2], status = 0, failed;
    pid_t child;

    if (pipe(ends) != 0) return -1;
    (void)fcntl(ends[0], F_SETFD, FD_CLOEXEC);
    (void)fcntl(ends[1], F_SETFD, FD_CLOEXEC);
    if (posix_spawn_file_actions_init(&actions) != 0) {
        close(ends[0]);
        close(ends[1]);
        return -1;
    }
    failed = posix_spawn_file_actions_adddup2(&actions, ends[0], 0) != 0
        || posix_spawn(&child, program, &actions, NULL, arguments, environment) != 0;
    posix_spawn_file_actions_destroy(&actions);
    close(ends[0]);
    if (failed) {
        close(ends[1]);
        return -1;
    }
    failed = write_all(ends[1], hash, strlen(hash)) != 0 || write_all(ends[1], "\n", 1) != 0;
    close(ends[1]);
    while (waitpid(child, &status, 0) < 0) {
        if (errno != EINTR) return -1;
    }
    return failed || !WIFEXITED(status) ? -1 : WEXITSTATUS(status);
}
