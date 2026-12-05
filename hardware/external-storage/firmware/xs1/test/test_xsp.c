// Host tests for xsp.c: the same code the board runs.
//
//   make -C test        (or: cc -O2 -o t test_xsp.c ../xsp.c -lm && ./t)
//
// Up packets (console -> XS-1) are decoded as the Pico does: from edge
// times with wobble, measured in 16 ns steps.  Down packets (XS-1 ->
// console) are timed the way a 6502 polling loop would see them: after each
// edge the console is busy for a while, then it polls every Q cycles, so an
// edge is seen at the first poll after it.

#include "../xsp.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

#define NTSC 1789773.0f
#define PAL  1662607.0f

static int fails;
#define CHECK(c, ...) do { if (!(c)) { fails++; printf("FAIL %s:%d: ", __FILE__, __LINE__); \
    printf(__VA_ARGS__); printf("\n"); } } while (0)

static uint32_t rng = 12345;
static uint32_t rnd(void) { rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5; return rng; }
static float frnd(float a) { return ((float)(rnd() % 20001) / 10000.0f - 1.0f) * a; }

// ---- a packet as a list of half cycles ---------------------------------------
typedef struct { float h[8000]; int n; } halves_t;
static void emit(void *ctx, float c) { halves_t *h = ctx; h->h[h->n++] = c; }

// ---- receivers ---------------------------------------------------------------
// The Pico: edges wobble by +-wob CPU cycles, timed in 16 ns steps.
static int feed_pico(xsp_rx_t *r, const halves_t *h, float cpu_hz, float wob) {
    double t = 0, last = 0;
    int got = 0;
    for (int i = 0; i < h->n; i++) {
        t += h->h[i];
        double edge = t + frnd(wob);
        double ns = (edge - last) * 1e9 / cpu_hz;
        last = edge;
        uint32_t q = (uint32_t)(ns / 16.0) * 16;
        got += xsp_rx_feed(r, q);
    }
    return got;
}

// The console: busy `work` cycles after each edge (`work_byte` after the
// 4th half of a byte), then polls every q cycles.  Returns packets decoded.
static int feed_console(xsp_rx_t *r, const halves_t *h, float q, float work,
                        float work_byte, float wob, int body_from) {
    double t = 0, seen = 0;
    int got = 0, sym = 0;
    for (int i = 0; i < h->n; i++) {
        t += h->h[i];
        double edge = t + frnd(wob);
        double busy = (i >= body_from && sym % 4 == 3) ? work_byte : work;
        double poll = seen + busy;
        if (edge > poll) poll += ceil((edge - poll) / q) * q;
        double half = poll - seen;
        seen = poll;
        if (i >= body_from) sym++;
        got += xsp_rx_feed(r, (uint32_t)(half * 1e9 / NTSC));
    }
    return got;
}

static void make_payload(uint8_t *p, int n) {
    for (int i = 0; i < n; i++) p[i] = (uint8_t)rnd();
}

// ---- tests -----------------------------------------------------------------
static void test_crc(void) {
    uint16_t c = xsp_crc16(0xFFFF, (const uint8_t *)"123456789", 9);
    CHECK(c == 0x29B1, "CRC-16/CCITT check value %04X", c);
}

static void test_pattern(void) {
    // what the 6502 does: v = seed, then v += 37 each byte, +1 more at 256
    uint8_t v = 0x5A;
    for (int i = 0; i < 512; i++) {                // READ gives up to 512
        if (i == 256) v++;
        CHECK(xsp_pattern(0x5A, (uint16_t)i) == v, "pattern byte %d", i);
        v += 37;
    }
}

static void test_exact(void) {
    static uint8_t p[XSP_MAX_PAYLOAD];
    int lens[] = { 0, 1, 2, 300, 512, 520 };
    for (int prof = 0; prof < 2; prof++)
        for (unsigned li = 0; li < sizeof lens / sizeof *lens; li++) {
            static halves_t h;
            h.n = 0;
            make_payload(p, lens[li]);
            xsp_send(&xsp_profiles[prof], XSP_T_REPLY, (uint8_t)li, p, lens[li],
                     XSP_PRE_DOWN, 0, emit, &h);
            xsp_stats_t st = {0};
            static xsp_rx_t r;
            xsp_rx_init(&r, 0, &xsp_profiles[prof], NTSC, &st);
            int got = feed_pico(&r, &h, NTSC, 0);
            CHECK(got == 1 && r.len == lens[li] && r.seq == li &&
                  memcmp(r.payload, p, (size_t)lens[li]) == 0,
                  "exact round trip, profile %d, %d bytes", prof, lens[li]);
        }
}

// Up: the console sends with its own B and D; XS-1 learns them and the clock.
static void test_up(float cpu_hz, const char *name, xsp_timing_t t, float wob, int n) {
    static uint8_t p[XSP_MAX_PAYLOAD];
    xsp_stats_t st = {0};
    static xsp_rx_t r;
    xsp_rx_init(&r, 1, NULL, 0, &st);
    int ok = 0;
    for (int i = 0; i < n; i++) {
        static halves_t h;
        h.n = 0;
        int len = (int)(rnd() % (XSP_MAX_PAYLOAD + 1));
        make_payload(p, len);
        // some nesp32-like noise first: short random halves
        for (int j = 0; j < 40; j++) h.h[h.n++] = 8.0f + (float)(rnd() % 300);
        xsp_send(&t, XSP_T_REQUEST, (uint8_t)i, p, len, XSP_PRE_UP, 1, emit, &h);
        int got = feed_pico(&r, &h, cpu_hz, wob);
        if (got == 1 && r.len == len && memcmp(r.payload, p, (size_t)len) == 0) ok++;
    }
    printf("up   %-4s B=%3.0f D=%3.0f wobble +-%.0f: %d/%d good, clock learned %.0f Hz\n",
           name, t.B, t.D, wob, ok, n, r.cpu_hz);
    CHECK(ok == n, "up %s: %d of %d", name, ok, n);
    CHECK(fabsf(r.cpu_hz - cpu_hz) < 0.005f * cpu_hz, "clock learned %.0f", r.cpu_hz);
}

// Down: XS-1's exact edges, read by a polling console.
static int test_down(int prof, float q, float work, float work_byte, float wob, int n) {
    static uint8_t p[512];
    xsp_stats_t st = {0};
    static xsp_rx_t r;
    xsp_rx_init(&r, 0, &xsp_profiles[prof], NTSC, &st);
    int ok = 0;
    for (int i = 0; i < n; i++) {
        static halves_t h;
        h.n = 0;
        make_payload(p, 512);
        xsp_send(&xsp_profiles[prof], XSP_T_REPLY, (uint8_t)i, p, 512, XSP_PRE_DOWN, 0, emit, &h);
        int body = XSP_PRE_DOWN + 2;              // data halves start after sync, guard
        int got = feed_console(&r, &h, q, work, work_byte, wob, body);
        if (got == 1 && memcmp(r.payload, p, 512) == 0) ok++;
    }
    printf("down profile %d, poll %2.0f, work %2.0f/%2.0f, wobble +-%.0f: %d/%d good"
           " (lost %u, crc %u)\n", prof, q, work, work_byte, wob, ok, n,
           (unsigned)st.lost, (unsigned)st.crc_bad);
    return ok;
}

static void test_corrupt(void) {
    static uint8_t p[64];
    int false_ok = 0;
    for (int i = 0; i < 2000; i++) {
        static halves_t h;
        h.n = 0;
        make_payload(p, 64);
        xsp_send(&xsp_profiles[0], XSP_T_REPLY, 1, p, 64, XSP_PRE_DOWN, 0, emit, &h);
        int at = XSP_PRE_DOWN + 2 + (int)(rnd() % (unsigned)(h.n - XSP_PRE_DOWN - 2 - XSP_TAIL));
        h.h[at] += (rnd() & 1 ? 1.0f : -1.0f) * xsp_profiles[0].D;   // one symbol off by one
        xsp_stats_t st = {0};
        static xsp_rx_t r;
        xsp_rx_init(&r, 0, &xsp_profiles[0], NTSC, &st);
        if (feed_pico(&r, &h, NTSC, 0) && memcmp(r.payload, p, 64) != 0) false_ok++;
    }
    CHECK(false_ok == 0, "%d corrupted packets passed", false_ok);
}

static void test_noise(void) {
    xsp_stats_t st = {0};
    static xsp_rx_t r;
    xsp_rx_init(&r, 1, NULL, 0, &st);
    int got = 0;
    for (int i = 0; i < 2000000; i++)
        got += xsp_rx_feed(&r, 2000 + rnd() % 400000);
    CHECK(got == 0, "%d packets out of noise", got);
    printf("noise: 2,000,000 random halves, %u preambles, %u syncs, %d packets\n",
           (unsigned)st.preambles, (unsigned)st.syncs, got);
}

int main(void) {
    test_crc();
    test_pattern();
    test_exact();
    xsp_timing_t up0 = { 128, 0, 68 }, up1 = { 96, 0, 40 }, up2 = { 64, 0, 24 };
    test_up(NTSC, "NTSC", up0, 3, 300);
    test_up(PAL, "PAL", up0, 3, 300);
    test_up(NTSC, "NTSC", up1, 3, 300);
    test_up(PAL, "PAL", up2, 2, 300);
    // a polling loop of 14 cycles, 30 cycles of work after an edge, 60 after
    // a byte's last half (storing it); edges from XS-1 are exact, the console's
    // own clock adds no wobble
    int a = test_down(0, 14, 30, 60, 0, 200);
    int b = test_down(1, 14, 30, 60, 0, 200);
    CHECK(a == 200, "down profile 0");
    CHECK(b == 200, "down profile 1");
    // too much work for profile 1's E: the test should see it fail
    int c = test_down(1, 14, 30, 140, 0, 50);
    CHECK(c < 50, "profile 1 with 140 cycles of byte work should fail");
    test_corrupt();
    test_noise();
    printf(fails ? "%d FAILED\n" : "all passed\n", fails);
    return fails != 0;
}
