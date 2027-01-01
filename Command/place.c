// The local time, which Blood can't ask the system for yet.
#include <stdint.h>
#include <string.h>
#include <time.h>

// `seconds` since 1970 as "2026-12-16 14:00" here. Bytes written, or 0.
int64_t morse_command_local(int64_t seconds, uint8_t *out, uint64_t room) {
    time_t when = (time_t)seconds;
    struct tm parts;
    char text[32];
    if (!localtime_r(&when, &parts)) return 0;
    size_t length = strftime(text, sizeof text, "%Y-%m-%d %H:%M", &parts);
    if (length > room) return 0;
    memcpy(out, text, length);
    return (int64_t)length;
}
