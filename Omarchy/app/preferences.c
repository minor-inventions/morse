// Write a private replacement beside its destination. The running service can
// read settings while the window is saving without ever seeing a partial file.
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

int64_t morse_ears_save(const char *dir, size_t size, const char *name, size_t len,
                        const char *text, size_t count) {
    if (!size || size > PATH_MAX - 64 || !len || len > 40) return -1;
    char root[PATH_MAX], path[PATH_MAX], tmp[PATH_MAX];
    snprintf(root, sizeof root, "%.*s", (int)size, dir);
    if (mkdir(root, 0700) && errno != EEXIST) return -1;
    snprintf(path, sizeof path, "%.*s/%.*s", (int)size, dir, (int)len, name);
    snprintf(tmp, sizeof tmp, "%.*s/.save-XXXXXX", (int)size, dir);
    int fd = mkstemp(tmp);
    if (fd < 0) return -1;
    size_t n = 0;
    while (n < count) {
        ssize_t written = write(fd, text + n, count - n);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) break;
        n += written;
    }
    if (close(fd) == 0 && n == count && rename(tmp, path) == 0) return 0;
    unlink(tmp);
    return -1;
}
