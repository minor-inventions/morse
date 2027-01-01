#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// Under the library lock. A killed writer can leave an incomplete print (checked before use),
// but never an extra temporary file with meeting data that deletion would miss.
bool morse_meaning_save(const char *path, size_t len, const void *data, size_t bytes) {
    char *name = strndup(path, len);
    if (!name) return false;
    int fd = -1;
    if (unlink(name) == 0 || errno == ENOENT)
        fd = open(name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    free(name);
    if (fd < 0) return false;
    ssize_t written;
    do { written = write(fd, data, bytes); } while (written < 0 && errno == EINTR);
    return close(fd) == 0 && written == (ssize_t)bytes;
}
