// Pairs this iPhone with itself and mounts Apple's developer image. Every call blocks: use a
// background thread. Failures are numbers, so nothing the phone says reaches a screen or a log.
#include <stddef.h>
#include <stdint.h>

typedef struct MorseHost MorseHost;
typedef struct MorsePhone MorsePhone;
typedef struct { uint8_t *bytes; size_t count; } MorseBytes;
void morse_bytes_free(MorseBytes bytes);

// The computer Morse poses as while pairing. `name` is what Settings lists. `service` and `txt`
// (a property list of strings) are what to advertise over Bonjour.
MorseHost *morse_host_new(const char *name, MorseBytes *service, MorseBytes *txt);
void morse_host_free(MorseHost *host);
// Pairs over a connection from this phone's Settings. `fd` stays the caller's; shut it down to cancel.
// Once per host. 1 on success, with the pairing to keep.
int32_t morse_host_accept(MorseHost *host, int32_t fd, MorseBytes *pairing);

// How far opening got: 0 done, 1 saved pairing, 2 dial, 3 greeting, 4 pairing check, 5 tunnel, 6 services.
// At 2 or 3, something else has the port. `rejected` is 1 when iOS doesn't know the pairing.
MorsePhone *morse_phone_open(uint16_t port, const uint8_t *pairing, size_t count, int32_t *stage, int32_t *rejected);
void morse_phone_close(MorsePhone *phone);
// The port the pairing service is on, or 0. Sends nothing about the pairing.
uint16_t morse_phone_find(uint32_t limit_ms);

// 0 unknown, 1 ready, 2 absent, 3 installed but not running, 4 Developer Mode is off.
int32_t morse_image_status(MorsePhone *phone);
// The request for Apple to sign the image in `directory` for this phone. 1 on success.
int32_t morse_image_request(MorsePhone *phone, const char *directory, MorseBytes *request);
// 1 installed, 2 already there, 0 not confirmed. Installs only when the phone says there's no image.
int32_t morse_image_install(MorsePhone *phone, const char *directory, const uint8_t *ticket, size_t count);
