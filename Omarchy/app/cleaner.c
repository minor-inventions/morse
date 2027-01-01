// Keep llama.cpp's ggml separate from the speech engine's copy. Only one take
// at a time uses this socket. Closing the app also closes the worker's stdin.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static pid_t worker;
static int channel;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static int start(const char *home, size_t size) {
    if (!size || size > PATH_MAX - 64) return -1;
    char exe[PATH_MAX], model[PATH_MAX], lib[PATH_MAX], backends[PATH_MAX];
    snprintf(exe, sizeof exe, "%.*s/cleaner/morse-cleaner", (int)size, home);
    const char *models = getenv("MORSE_MODELS");
    if (models && strlen(models) > PATH_MAX - 64) return -1;
    snprintf(model, sizeof model, "%.*s/openwhispr-small.gguf", models ? PATH_MAX : (int)size, models ? models : home);
    snprintf(lib, sizeof lib, "LD_LIBRARY_PATH=%.*s/cleaner/lib", (int)size, home);
    snprintf(backends, sizeof backends, "MORSE_LLAMA_LIB=%.*s/cleaner/lib", (int)size, home);
    if (access(model, R_OK) || access(exe, X_OK)) return -1;

    int pair[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, pair)) return -1;
    posix_spawn_file_actions_t actions;
    int failed = posix_spawn_file_actions_init(&actions);
    if (!failed) {
        char *args[] = {exe, model, NULL}, *env[] = {lib, backends, NULL};
        pid_t pid;
        failed = posix_spawn_file_actions_adddup2(&actions, pair[1], STDIN_FILENO)
            || posix_spawn_file_actions_adddup2(&actions, pair[1], STDOUT_FILENO)
            || posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
            || posix_spawn_file_actions_addclosefrom_np(&actions, 3)
            || posix_spawn(&pid, exe, &actions, NULL, args, env);
        posix_spawn_file_actions_destroy(&actions);
        if (!failed) worker = pid;
    }
    close(pair[1]);
    if (failed) { close(pair[0]); return -1; }
    channel = pair[0];
    return 0;
}

static int64_t now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static int64_t request(const char *home, size_t size, const char *text, size_t len, char *out, size_t cap) {
    if (!len || len > 4096 || memchr(text, '\n', len) || memchr(text, 0, len)) return -1;
    if (!worker && start(home, size)) return -1;
    int64_t end = now_ms() + 4000;
    if (send(channel, text, len, MSG_NOSIGNAL | MSG_DONTWAIT) != (ssize_t)len ||
        send(channel, "\n", 1, MSG_NOSIGNAL | MSG_DONTWAIT) != 1) goto failed;
    size_t used = 0;
    while (used < cap) {
        struct pollfd p = { .fd = channel, .events = POLLIN };
        int remaining = (int)(end - now_ms());
        if (remaining <= 0) break;
        int ready = poll(&p, 1, remaining);
        if (ready < 0 && errno == EINTR) continue;
        if (ready <= 0) break;
        ssize_t n = recv(channel, out + used, cap - used, MSG_DONTWAIT);
        if (n <= 0) break;
        used += n;
        if (out[used - 1] == '\n') return (int64_t)used - 1;
    }
failed:
    close(channel);
    kill(worker, SIGKILL);
    while (waitpid(worker, NULL, 0) < 0 && errno == EINTR) {}
    worker = 0;
    return -1;
}

int64_t morse_ears_clean(const char *home, size_t size, const char *text, size_t len, char *out, size_t cap) {
    if (pthread_mutex_trylock(&lock)) return -1;
    int64_t n = request(home, size, text, len, out, cap);
    pthread_mutex_unlock(&lock);
    return n;
}

void morse_ears_warm(const char *home, size_t size) {
    if (pthread_mutex_trylock(&lock)) return;
    if (!worker) start(home, size);
    pthread_mutex_unlock(&lock);
}
