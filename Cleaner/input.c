#include <stdint.h>
#include <stdio.h>

// Always drain a bad frame so the next dictation starts on a line boundary.
int64_t polish_read(unsigned char *out, size_t capacity) {
    size_t n = 0;
    int c;
    while ((c = getchar()) != '\n') {
        if (c == EOF) return -1;
        if (!c || c == '\r' || n == capacity) n = capacity;
        else out[n++] = c;
    }
    return n == capacity ? 0 : (int64_t)n;
}
