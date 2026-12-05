// XSP: XS-1's protocol on the Family BASIC keyboard's tape jacks.
// See ../../README.md, sections 3 and 4.
//
// This file and xsp.c are plain C with no Pico SDK in them, so the host
// tests (test/) run the same code as the board.
//
// Every half cycle (edge to edge) carries 2 bits by its length:
//     half = B + k * D      (k = 0..3), plus E on the first half of a byte
// All lengths are in CPU cycles of the console.

#ifndef XSP_H
#define XSP_H

#include <stdint.h>

#define XSP_P            200.0f   // preamble half, CPU cycles
#define XSP_SYNC         600.0f   // sync half (3P)
#define XSP_HDR_LEN      6
#define XSP_MAX_PAYLOAD  520
#define XSP_MAGIC        0x58     // 'X'
#define XSP_T_REQUEST    0x51
#define XSP_T_REPLY      0x52
#define XSP_HDR_KEY      0xA5
#define XSP_PRE_DOWN     32       // preamble halves XS-1 sends
#define XSP_PRE_UP       16       // preamble halves the console sends
#define XSP_PRE_NEED     12       // preamble halves a receiver needs
#define XSP_GAP          4        // halves of P after the header
#define XSP_TAIL         2
#define XSP_TRAIN        4        // training halves of each length (up only)

// Commands (first payload byte of a request)
enum {
    XSP_HELLO = 0x01, XSP_DIR = 0x02, XSP_STAT = 0x03, XSP_OPEN = 0x04,
    XSP_READ = 0x05, XSP_WRITE = 0x06, XSP_CLOSE = 0x07, XSP_CREATE = 0x08,
    XSP_DELETE = 0x09, XSP_RENAME = 0x0A, XSP_SETDATE = 0x0B, XSP_SWEEP = 0x0C,
    // speed-test commands (this firmware only)
    XSP_ECHO = 0x40, XSP_PATTERN = 0x41, XSP_STATS = 0x42,
    XSP_SETPROFILE = 0x43, XSP_CLEARSTATS = 0x44, XSP_TIME = 0x45,
};

// Status codes (first payload byte of a reply)
enum {
    XSP_OK = 0x00, XSP_NOCARD = 0x01, XSP_NOTFOUND = 0x02, XSP_EXISTS = 0x03,
    XSP_FULL = 0x04, XSP_BADHANDLE = 0x05, XSP_BADCMD = 0x07,
    XSP_IOERR = 0x08, XSP_READONLY = 0x09, XSP_BADNAME = 0x0A,
};

typedef struct {
    float B, E, D;                // CPU cycles
} xsp_timing_t;

// Down profiles (README, section 3).  Bring-up sets the final numbers.
extern const xsp_timing_t xsp_profiles[2];

// ---- CRC-16/CCITT (poly $1021, start $FFFF) and the header check ----------
uint16_t xsp_crc16(uint16_t crc, const uint8_t *p, int n);
uint8_t xsp_hdr_check(const uint8_t *hdr5);

// The speed-test pattern: byte i of block `seed`.  Easy on a 6502: start at
// seed, add 37 every byte, and 1 more at byte 256.
static inline uint8_t xsp_pattern(uint8_t seed, uint16_t i) {
    return (uint8_t)(seed + 37u * i + (i >> 8));
}

// ---- sending ---------------------------------------------------------------
// emit() gets every half cycle in order, in CPU cycles.
typedef void (*xsp_emit_fn)(void *ctx, float cycles);

// One whole packet: preamble (pre halves), sync, guard, training if `train`,
// header, gap, payload, CRC, tail.
void xsp_send(const xsp_timing_t *t, uint8_t type, uint8_t seq,
              const uint8_t *payload, int len, int pre, int train,
              xsp_emit_fn emit, void *ctx);

// ---- receiving -------------------------------------------------------------
typedef struct {
    uint32_t halves;              // half cycles fed in
    uint32_t preambles;           // preambles long enough to use
    uint32_t syncs;               // syncs found
    uint32_t guard_bad;           // no guard after a sync
    uint32_t train_bad;           // training made no sense
    uint32_t lost;                // a half that was no symbol
    uint32_t hdr_bad;             // header read, but wrong
    uint32_t gap_bad;             // no gap after the header
    uint32_t crc_bad;             // packet read, CRC wrong
    uint32_t ok;                  // good packets
} xsp_stats_t;

enum { XR_HUNT, XR_GUARD, XR_TRAIN, XR_HDR, XR_GAP, XR_BODY };

typedef struct {
    // set up by xsp_rx_init
    int trained;                  // 1: learn B, D (and the clock) from the packet
    xsp_timing_t t;               // fixed timing (trained = 0), or learned
    float cpu_hz;                 // fixed, or learned from the preamble
    xsp_stats_t *st;
    // state
    int state;
    float pre_avg_ns;             // running preamble half, in ns
    int pre_n;
    float pre_sum_ns;
    float tr[2 * XSP_TRAIN];
    int tr_n, gap_n, half_i, nbytes, need;
    uint8_t cur;
    // the packet, once xsp_rx_feed returns 1
    uint8_t buf[XSP_HDR_LEN + XSP_MAX_PAYLOAD + 2];
    uint8_t type, seq;
    int len;                      // payload length
    const uint8_t *payload;       // = buf + XSP_HDR_LEN
} xsp_rx_t;

// trained = 1: up packets (XS-1 reading the console); the console's clock is
// learned from the preamble.  trained = 0: down packets with timing t at
// cpu_hz (the console's reader, as the host tests and the loopback test
// play it).
void xsp_rx_init(xsp_rx_t *r, int trained, const xsp_timing_t *t,
                 float cpu_hz, xsp_stats_t *st);
void xsp_rx_reset(xsp_rx_t *r);
// Feed one half cycle, in ns.  Returns 1 when a good packet is in r.
int xsp_rx_feed(xsp_rx_t *r, uint32_t half_ns);

#endif
