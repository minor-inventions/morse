// The two things Blood can't ask the system yet: where this program is, and the local time.
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#include <sys/syslimits.h>

// Bytes written to `out`, or 0.
int64_t morse_command_program(uint8_t *out, uint64_t room) {
    char path[PATH_MAX], real[PATH_MAX];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) != 0 || !realpath(path, real)) return 0;
    size_t length = strlen(real);
    if (length > room) return 0;
    memcpy(out, real, length);
    return (int64_t)length;
}
#else
int64_t morse_command_program(uint8_t *out, uint64_t room) {
    (void)out;
    (void)room;
    return 0;
}
#endif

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
