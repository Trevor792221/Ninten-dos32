// XS-1's card: the file commands of XSP (../../README.md, section 6) on a
// FAT card, in its /ND32/ folder.

#ifndef CARD_H
#define CARD_H

#include <stdbool.h>
#include <stdint.h>

#define CARD_HANDLES 4

// Mount the card if it isn't, at most every 2 s unless `now` is set (a
// HELLO, or the command line).  True if it is mounted.
bool card_mount(bool now);
bool card_mounted(void);
// Free space in KB (0 with no card)
uint32_t card_free_kb(void);
// The highest down profile /ND32/XS1.CFG allows ("maxprofile=0"), or -1
int card_max_profile(void);

// A file command: p = the request's payload (command first), n its length.
// Writes the reply's data (after the status byte) to out, its length to
// *out_len, and returns the status.
uint8_t card_command(const uint8_t *p, int n, uint8_t *out, int *out_len);

// SETDATE: FAT date and time, for the files' times
void card_set_date(uint16_t date, uint16_t time);

// Call often: writes what's waiting after 2 s without a request.  True
// while a file is open for writing or has writes waiting (for the LED).
bool card_idle(uint32_t ms_since_request);

// For the command line
void card_print(void);
void card_list(void);

#endif
