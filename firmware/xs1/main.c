// XS-1 firmware: XSP on the tape jacks, with the files on a microSD card
// and the speed tests.
//
// It answers XSP requests from the console: HELLO, the file commands (on
// the card's /ND32/ folder, card.c), SETDATE, SWEEP and the speed-test
// commands.  It plays and measures jacktest tone sweeps, streams test
// packets for a console reader, and can test itself with a wire from GP3 to
// GP2.  A command line on USB serial (115200, any terminal) runs the tests
// and prints what happened.  Type "help".
//
// Wiring: README.md in this folder, and ../../wiring.svg.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

#include "pico/stdlib.h"
#include "pico/multicore.h"
#include "hardware/pio.h"
#include "hardware/clocks.h"
#include "hardware/dma.h"

#include "edges.pio.h"
#include "xsp.h"
#include "card.h"
#include "my_rtc.h"            // time_init: the FatFs library's clock

#define PIN_IN   2              // SAVE, through the comparator
#define PIN_OUT  3              // LOAD, through the divider
#define PIN_BTN  15             // to GND
#ifdef PICO_DEFAULT_LED_PIN
#define PIN_LED  PICO_DEFAULT_LED_PIN
#endif

#define FW_VERSION 0x0003       // 0.3: the SD card
#define NTSC_HZ  1789773.0f
#define PAL_HZ   1662607.0f

static PIO pio = pio0;
static uint sm_rx, sm_tx;
static float sys_hz;

// ---- settings -----------------------------------------------------------------
static float tx_cpu_hz = NTSC_HZ;        // the console's clock, for down timing
static xsp_timing_t down;                 // down timing in use
static int down_profile = 0;              // -1: custom (SETPROFILE / "profile B E D")
static int max_profile = 1;               // HELLO never picks more than this
static xsp_stats_t st_up;                 // what XS-1 has read
static uint32_t tx_packets, rx_overflow;

// ---- received half cycles, from core 1 ----------------------------------------
#define RING 8192
static volatile uint32_t ring[RING];
static volatile uint32_t ring_w, ring_r;

static void core1_main(void) {
    for (;;) {
        uint32_t v = pio_sm_get_blocking(pio, sm_rx);
        uint32_t w = ring_w;
        if (w - ring_r >= RING) { rx_overflow++; continue; }
        ring[w % RING] = v;
        ring_w = w + 1;
    }
}

static void rx_flush(void) { ring_r = ring_w; }

// The next half cycle, in ns, and whether it was high.  false if none yet.
static bool rx_half(uint32_t *ns, bool *high) {
    uint32_t r = ring_r;
    if (r == ring_w) return false;
    uint32_t v = ring[r % RING];
    ring_r = r + 1;
    bool h = (v & 0x80000000u) != 0;
    uint32_t c = h ? ~v : v;
    double pio_cycles = 2.0 * c + 4.0;
    *ns = (uint32_t)(pio_cycles * 1e9 / sys_hz);
    if (high) *high = h;
    return true;
}

// ---- sending -----------------------------------------------------------------
static void led(bool on) {
#ifdef PIN_LED
    gpio_put(PIN_LED, on);
#else
    (void)on;
#endif
}

static void tx_pio(double pio_cycles) {
    double w = pio_cycles - 5.0;
    if (w < 0) w = 0;
    pio_sm_put_blocking(pio, sm_tx, (uint32_t)(w + 0.5));
}

static void tx_emit(void *ctx, float cpu_cycles) {
    (void)ctx;
    tx_pio((double)cpu_cycles * sys_hz / tx_cpu_hz);
}

static void tx_wait(void) {
    while (!pio_sm_is_tx_fifo_empty(pio, sm_tx)) tight_loop_contents();
    sleep_us(1000);                         // the last half
}

static void send_reply(uint8_t seq, const uint8_t *payload, int len, const xsp_timing_t *t) {
    led(true);
    xsp_send(t, XSP_T_REPLY, seq, payload, len, XSP_PRE_DOWN, 0, tx_emit, NULL);
    tx_wait();
    led(false);
    tx_packets++;
}

// While the card works, the line plays preamble halves on its own (a DMA
// channel feeding one word to the PIO over and over), so the console hears
// "busy", not silence.  The reply's own preamble follows straight on.
static int busy_ch = -1;
static uint32_t busy_word;

static void busy_start(void) {
    double w = (double)XSP_P * sys_hz / tx_cpu_hz - 5.0;
    busy_word = (uint32_t)(w + 0.5);
    dma_channel_config c = dma_channel_get_default_config((uint)busy_ch);
    channel_config_set_transfer_data_size(&c, DMA_SIZE_32);
    channel_config_set_read_increment(&c, false);
    channel_config_set_write_increment(&c, false);
    channel_config_set_dreq(&c, pio_get_dreq(pio, sm_tx, true));
    dma_channel_configure((uint)busy_ch, &c, &pio->txf[sm_tx], &busy_word, 0x0FFFFFFF, true);
    led(true);
}

static void busy_stop(void) {
    dma_channel_abort((uint)busy_ch);
}

static void set_profile(int p) {
    down_profile = p;
    down = xsp_profiles[p];
}

// ---- tone sweeps (jacktest) ---------------------------------------------------
// The same tones as NESOS's linktest (tools/vidstream.py): half cycles of
// 44, 28, ... 2 samples at 44.1 kHz, 0.6 s each, 0.4 s of silence between.
// "wide" adds 13, 16, 19 and 22 kHz.
static const int link_halves[] = { 44, 28, 20, 14, 10, 8, 6, 5, 4, 3, 2 };
static const float wide_hz[] = { 13000, 16000, 19000, 22000 };

static void play_tone(double half_s, double before_s) {
    tx_pio(before_s * sys_hz);                       // silence (one edge, then nothing)
    int n = (int)(0.6 / half_s) & ~1;
    for (int i = 0; i < n; i++) tx_pio(half_s * sys_hz);
}

static void play_sweep(bool wide) {
    led(true);
    int nt = sizeof link_halves / sizeof *link_halves;
    for (int i = 0; i < nt; i++)
        play_tone(link_halves[i] / 44100.0, i == 0 ? 0.5 : 0.4);
    if (wide)
        for (unsigned i = 0; i < sizeof wide_hz / sizeof *wide_hz; i++)
            play_tone(1.0 / (2.0 * wide_hz[i]), 0.4);
    tx_pio(0.4 * sys_hz);
    tx_wait();
    led(false);
}

// What a tone looked like, as linktest prints it.
typedef struct { float hz, skew, jitter; int halves; } tone_t;

static int tone_rating(float jitter) { return jitter <= 0.20f ? 0 : jitter <= 0.40f ? 1 : 2; }
static const char *rating_name[] = { "ok", "poor", "bad" };

// Halves of one tone (settling halves already dropped) -> tone_t.
static bool analyse(const uint32_t *ns, const bool *hi, int n, tone_t *t) {
    if (n < 64) return false;
    if (n > 256) n = 256;
    n &= ~1;
    double sh = 0, sl = 0, sum = 0, cmin = 1e18, cmax = 0;
    int nh = 0, nl = 0;
    for (int i = 0; i < n; i++) {
        sum += ns[i];
        if (hi[i]) { sh += ns[i]; nh++; } else { sl += ns[i]; nl++; }
        if (i & 1) {
            double c = (double)ns[i - 1] + ns[i];
            if (c < cmin) cmin = c;
            if (c > cmax) cmax = c;
        }
    }
    double half = sum / n, cycle = 2 * half;
    t->hz = (float)(1e9 / cycle);
    t->skew = (nh && nl) ? (float)((sh / nh - sl / nl) / cycle) : 0.0f;
    t->jitter = (float)((cmax - cmin) / cycle);
    t->halves = n;
    return true;
}

// Listen for a tone sweep on SAVE.  Ends after 1.5 s of silence once a tone
// has been heard, after `limit_s`, or (from the command line) on a key.
#define MAX_TONES 24
static int measure_sweep(tone_t *tones, float limit_s, bool key_stops) {
    static uint32_t ns[300];
    static bool hi[300];
    int n = 0, settle = 0, nt = 0;
    bool heard = false;
    uint64_t start = time_us_64(), last_edge = start;
    rx_flush();
    for (;;) {
        uint32_t h;
        bool high;
        uint64_t now = time_us_64();
        if (rx_half(&h, &high)) {
            last_edge = now;
            if (h > 3000000u) {                  // silence: a tone ended
                tone_t t;
                if (nt < MAX_TONES && analyse(ns, hi, n, &t)) { tones[nt++] = t; heard = true; }
                n = 0;
                settle = 0;
                continue;
            }
            if (settle < 8) { settle++; continue; }
            if (n < 300) { ns[n] = h; hi[n] = high; n++; }
            continue;
        }
        if (heard && now - last_edge > 1500000) break;
        if (now - start > (uint64_t)(limit_s * 1e6f)) break;
        if (key_stops && getchar_timeout_us(0) != PICO_ERROR_TIMEOUT) break;
    }
    tone_t t;                                    // a last tone without silence after it
    if (nt < MAX_TONES && analyse(ns, hi, n, &t)) tones[nt++] = t;
    return nt;
}

static void print_tones(const tone_t *t, int n) {
    printf("  freq      skew   jitter\n");
    for (int i = 0; i < n; i++)
        printf("  %5.0f Hz  %+4.0f%%  %4.0f%%  %s\n", t[i].hz, t[i].skew * 100,
               t[i].jitter * 100, rating_name[tone_rating(t[i].jitter)]);
    if (!n) printf("  no tones heard\n");
}

// ---- answering the console -----------------------------------------------------
static uint8_t reply[1 + XSP_MAX_PAYLOAD];
static int reply_len;
static uint8_t last_seq;
static bool have_last;
static xsp_timing_t last_timing;

static void put32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); p[2] = (uint8_t)(v >> 16); p[3] = (uint8_t)(v >> 24);
}

static void handle_request(const xsp_rx_t *rx) {
    tx_cpu_hz = rx->cpu_hz;                     // answer at the console's own clock
    sleep_us(200);
    if (have_last && rx->seq == last_seq) {     // a resend: the same reply again
        send_reply(last_seq, reply, reply_len, &last_timing);
        return;
    }
    const uint8_t *p = rx->payload;
    int n = rx->len;
    uint8_t cmd = n ? p[0] : 0;
    xsp_timing_t t = down;                      // the reply's timing
    int after = 0;                              // 1: sweep down, 2: measure up
    bool wide = false;
    reply[0] = XSP_OK;
    reply_len = 1;

    switch (cmd) {
    case XSP_HELLO: {
        busy_start();                            // mounting and free space take a while
        bool in = card_mount(true);
        uint32_t kb = card_free_kb();
        busy_stop();
        int mask = n > 2 ? p[2] : 1, best = 0, top = max_profile;
        if (in && card_max_profile() >= 0 && card_max_profile() < top) top = card_max_profile();
        for (int i = 0; i <= top && i < 2; i++) if (mask & (1 << i)) best = i;
        uint8_t *r = reply + 1;
        r[0] = 1;                                // XSP version
        r[1] = FW_VERSION >> 8; r[2] = FW_VERSION & 0xFF;
        r[3] = in ? 1 : 0;                       // flags: bit 0 card in
        r[4] = (uint8_t)kb; r[5] = (uint8_t)(kb >> 8); r[6] = (uint8_t)(kb >> 16);
        r[7] = (uint8_t)best;
        reply_len = 9;
        t = xsp_profiles[0];                     // HELLO is answered in profile 0
        set_profile(best);
        break;
    }
    case XSP_ECHO:
        memcpy(reply + 1, p + 1, (size_t)(n - 1 > 0 ? n - 1 : 0));
        reply_len = n > 0 ? n : 1;
        break;
    case XSP_PATTERN: {
        uint8_t seed = n > 1 ? p[1] : 0;
        int count = n > 3 ? (p[2] | p[3] << 8) : 512;
        if (count > XSP_MAX_PAYLOAD - 1) count = XSP_MAX_PAYLOAD - 1;
        for (int i = 0; i < count; i++) reply[1 + i] = xsp_pattern(seed, (uint16_t)i);
        reply_len = 1 + count;
        break;
    }
    case XSP_STATS: {
        const uint32_t v[] = { st_up.halves, st_up.preambles, st_up.syncs, st_up.guard_bad,
                               st_up.train_bad, st_up.lost, st_up.hdr_bad, st_up.gap_bad,
                               st_up.crc_bad, st_up.ok, tx_packets };
        for (unsigned i = 0; i < sizeof v / sizeof *v; i++) put32(reply + 1 + 4 * i, v[i]);
        reply_len = 1 + 4 * (int)(sizeof v / sizeof *v);
        break;
    }
    case XSP_TIME:                               // XS-1's clock, us, for the
        put32(reply + 1, time_us_32());          //   console's bytes a second
        reply_len = 5;
        break;
    case XSP_CLEARSTATS:
        memset(&st_up, 0, sizeof st_up);
        tx_packets = 0;
        break;
    case XSP_SETPROFILE:
        if (n >= 7) {
            xsp_timing_t c = { (float)(p[1] | p[2] << 8), (float)(p[3] | p[4] << 8),
                               (float)(p[5] | p[6] << 8) };
            if (c.B >= 32 && c.D >= 8) { down = c; down_profile = -1; }
            else reply[0] = XSP_BADCMD;
        } else reply[0] = XSP_BADCMD;
        break;                                   // answered in the old timing
    case XSP_SWEEP:
        after = (n > 1 && (p[1] & 1)) ? 2 : 1;
        wide = n > 1 && (p[1] & 2);
        break;
    case XSP_DIR: case XSP_STAT: case XSP_OPEN: case XSP_READ: case XSP_WRITE:
    case XSP_CLOSE: case XSP_CREATE: case XSP_DELETE: case XSP_RENAME: {
        int len = 0;
        busy_start();
        reply[0] = card_command(p, n, reply + 1, &len);
        busy_stop();
        reply_len = 1 + len;
        break;
    }
    case XSP_SETDATE:
        if (n >= 5) card_set_date((uint16_t)(p[1] | p[2] << 8), (uint16_t)(p[3] | p[4] << 8));
        else reply[0] = XSP_BADCMD;
        break;
    default:
        reply[0] = XSP_BADCMD;
    }

    last_seq = rx->seq;
    have_last = true;
    last_timing = t;
    send_reply(rx->seq, reply, reply_len, &t);
    printf("request %02X seq %u: status %02X, %d bytes back (console clock %.0f Hz)\n",
           cmd, rx->seq, reply[0], reply_len - 1, rx->cpu_hz);

    if (after == 1) {
        sleep_ms(300);
        printf("playing the sweep%s\n", wide ? " (wide)" : "");
        play_sweep(wide);
    } else if (after == 2) {
        static tone_t tones[MAX_TONES];
        printf("measuring the console's sweep...\n");
        int nt = measure_sweep(tones, 30.0f, false);
        print_tones(tones, nt);
        reply[0] = XSP_OK;
        reply[1] = (uint8_t)nt;
        for (int i = 0; i < nt; i++) {           // per tone: Hz, skew and jitter in 0.1 %
            uint8_t *q = reply + 2 + 6 * i;
            int hz = (int)tones[i].hz, sk = (int)lroundf(tones[i].skew * 1000);
            int ji = (int)lroundf(tones[i].jitter * 1000);
            q[0] = (uint8_t)hz; q[1] = (uint8_t)(hz >> 8);
            q[2] = (uint8_t)sk; q[3] = (uint8_t)(sk >> 8);
            q[4] = (uint8_t)ji; q[5] = (uint8_t)(ji >> 8);
        }
        reply_len = 2 + 6 * nt;
        sleep_us(200);
        send_reply(rx->seq, reply, reply_len, &t);
    }
    rx_flush();
}

// ---- tests from the command line -------------------------------------------------
static bool key(void) { return getchar_timeout_us(0) != PICO_ERROR_TIMEOUT; }

static void print_timing(void) {
    if (down_profile >= 0) printf("profile %d: ", down_profile);
    else printf("custom: ");
    printf("B %.0f, E %.0f, D %.0f CPU cycles", down.B, down.E, down.D);
    float per_byte = 4 * down.B + down.E + 6 * down.D;
    printf(" (about %.0f bit/s raw at %.0f Hz)\n", 8.0f * tx_cpu_hz / per_byte, tx_cpu_hz);
}

static void print_stats(void) {
    printf("read from the console: %lu halves, %lu preambles, %lu syncs, %lu good packets\n",
           (unsigned long)st_up.halves, (unsigned long)st_up.preambles,
           (unsigned long)st_up.syncs, (unsigned long)st_up.ok);
    printf("  lost: guard %lu, training %lu, symbol %lu, header %lu, gap %lu, crc %lu\n",
           (unsigned long)st_up.guard_bad, (unsigned long)st_up.train_bad,
           (unsigned long)st_up.lost, (unsigned long)st_up.hdr_bad,
           (unsigned long)st_up.gap_bad, (unsigned long)st_up.crc_bad);
    printf("sent: %lu packets; receive overflows %lu\n",
           (unsigned long)tx_packets, (unsigned long)rx_overflow);
}

// stream N GAP: PATTERN replies, seq 0, 1, 2 ..., each 512 bytes from
// seed = seq, GAP ms apart.  For a console that only reads.
static void cmd_stream(int count, int gap_ms) {
    static uint8_t p[513];
    printf("streaming %d packets, %d ms apart, any key stops\n", count, gap_ms);
    print_timing();
    uint64_t t0 = time_us_64();
    int i;
    for (i = 0; i < count && !key(); i++) {
        p[0] = XSP_OK;
        for (int j = 0; j < 512; j++) p[1 + j] = xsp_pattern((uint8_t)i, (uint16_t)j);
        send_reply((uint8_t)i, p, 513, &down);
        sleep_ms((uint32_t)gap_ms);
    }
    double s = (time_us_64() - t0) / 1e6;
    printf("%d packets in %.2f s: %.0f bytes/s of data, gaps included\n", i, s, i * 512 / s);
}

// loop N: needs a wire from GP3 to GP2 (or the output stage into the input
// stage).  Sends N down packets and N up packets and decodes them here.
static void cmd_loop(int count) {
    static uint8_t p[512];
    static xsp_rx_t rx;
    xsp_stats_t sd = {0}, su = {0};
    int ok_down = 0, ok_up = 0;
    printf("loopback, %d packets each way (GP3 wired to GP2)\n", count);
    print_timing();
    for (int i = 0; i < count && !key(); i++) {
        for (int j = 0; j < 512; j++) p[j] = xsp_pattern((uint8_t)i, (uint16_t)j);
        for (int way = 0; way < 2; way++) {
            rx_flush();
            led(true);
            if (way == 0) {
                xsp_send(&down, XSP_T_REPLY, (uint8_t)i, p, 512, XSP_PRE_DOWN, 0, tx_emit, NULL);
                xsp_rx_init(&rx, 0, &down, tx_cpu_hz, &sd);
            } else {
                xsp_timing_t up = { down.B, 0, down.D };
                xsp_send(&up, XSP_T_REQUEST, (uint8_t)i, p, 512, XSP_PRE_UP, 1, tx_emit, NULL);
                xsp_rx_init(&rx, 1, NULL, 0, &su);
            }
            tx_wait();
            led(false);
            uint32_t ns;
            int got = 0;
            while (rx_half(&ns, NULL)) got += xsp_rx_feed(&rx, ns);
            if (got && memcmp(rx.payload, p, 512) == 0) {
                if (way == 0) ok_down++; else ok_up++;
            }
        }
    }
    printf("down: %d/%d good (lost %lu, crc %lu)\n", ok_down, count,
           (unsigned long)sd.lost, (unsigned long)sd.crc_bad);
    printf("up:   %d/%d good (lost %lu, crc %lu), clock learned %.0f Hz\n", ok_up, count,
           (unsigned long)su.lost, (unsigned long)su.crc_bad, rx.cpu_hz);
}

static void cmd_raw(void) {
    printf("every half on SAVE, in us (H = high, L = low); any key stops\n");
    rx_flush();
    int col = 0;
    while (!key()) {
        uint32_t ns;
        bool high;
        if (!rx_half(&ns, &high)) continue;
        printf("%c%.1f%s", high ? 'H' : 'L', ns / 1000.0, ++col % 8 ? " " : "\n");
    }
    printf("\n");
}

static void help(void) {
    printf("XS-1 firmware %d.%d\n", FW_VERSION >> 8, FW_VERSION & 0xFF);
    printf("  card                the SD card: mounted, free space\n");
    printf("  ls                  what's in /ND32/, and what the console sees\n");
    printf("  status              timing, clock and counters\n");
    printf("  profile 0|1         down timing from the table\n");
    printf("  profile B E D       down timing in CPU cycles\n");
    printf("  maxprofile 0|1      the fastest profile HELLO may pick\n");
    printf("  clock ntsc|pal|HZ   the console's clock (learned from each request anyway)\n");
    printf("  sweep [wide]        play the jacktest tone sweep into LOAD\n");
    printf("  measure             time a tone sweep on SAVE (jacktest out, or tsave)\n");
    printf("  stream [N] [MS]     N pattern packets, MS ms apart (default 100, 20)\n");
    printf("  loop [N]            loopback test, GP3 wired to GP2 (default 100)\n");
    printf("  raw                 print every half cycle heard on SAVE\n");
    printf("  clear               zero the counters\n");
    printf("The console's XSP requests are answered all the time in between.\n");
}

static void command(char *line) {
    char *w[5] = {0};
    int n = 0;
    for (char *t = strtok(line, " \t"); t && n < 5; t = strtok(NULL, " \t")) w[n++] = t;
    if (!n) return;
    if (!strcmp(w[0], "help") || !strcmp(w[0], "?")) help();
    else if (!strcmp(w[0], "card")) card_print();
    else if (!strcmp(w[0], "ls")) card_list();
    else if (!strcmp(w[0], "status")) {
        print_timing();
        print_stats();
    } else if (!strcmp(w[0], "profile") && n == 2) {
        int p = atoi(w[1]);
        if (p == 0 || p == 1) set_profile(p);
        print_timing();
    } else if (!strcmp(w[0], "profile") && n == 4) {
        xsp_timing_t c = { (float)atof(w[1]), (float)atof(w[2]), (float)atof(w[3]) };
        if (c.B >= 32 && c.D >= 8) { down = c; down_profile = -1; }
        print_timing();
    } else if (!strcmp(w[0], "maxprofile") && n == 2) {
        max_profile = atoi(w[1]) ? 1 : 0;
        printf("HELLO picks up to profile %d\n", max_profile);
    } else if (!strcmp(w[0], "clock") && n == 2) {
        if (!strcmp(w[1], "ntsc")) tx_cpu_hz = NTSC_HZ;
        else if (!strcmp(w[1], "pal")) tx_cpu_hz = PAL_HZ;
        else if (atof(w[1]) > 1e6) tx_cpu_hz = (float)atof(w[1]);
        printf("console clock %.0f Hz\n", tx_cpu_hz);
    } else if (!strcmp(w[0], "sweep")) {
        bool wide = n > 1 && !strcmp(w[1], "wide");
        printf("playing the sweep%s\n", wide ? " (wide)" : "");
        play_sweep(wide);
        printf("done\n");
    } else if (!strcmp(w[0], "measure")) {
        static tone_t tones[MAX_TONES];
        printf("listening on SAVE; any key stops\n");
        print_tones(tones, measure_sweep(tones, 600.0f, true));
    } else if (!strcmp(w[0], "stream")) {
        cmd_stream(n > 1 ? atoi(w[1]) : 100, n > 2 ? atoi(w[2]) : 20);
    } else if (!strcmp(w[0], "loop")) {
        cmd_loop(n > 1 ? atoi(w[1]) : 100);
    } else if (!strcmp(w[0], "raw")) {
        cmd_raw();
    } else if (!strcmp(w[0], "clear")) {
        memset(&st_up, 0, sizeof st_up);
        tx_packets = rx_overflow = 0;
        printf("counters zeroed\n");
    } else printf("what? (help lists the commands)\n");
}

int main(void) {
    stdio_init_all();
#ifdef PIN_LED
    gpio_init(PIN_LED);
    gpio_set_dir(PIN_LED, GPIO_OUT);
#endif
    gpio_init(PIN_BTN);
    gpio_set_dir(PIN_BTN, GPIO_IN);
    gpio_pull_up(PIN_BTN);

    sys_hz = (float)clock_get_hz(clk_sys);
    sm_rx = pio_claim_unused_sm(pio, true);
    sm_tx = pio_claim_unused_sm(pio, true);
    edge_rx_init(pio, sm_rx, pio_add_program(pio, &edge_rx_program), PIN_IN);
    edge_tx_init(pio, sm_tx, pio_add_program(pio, &edge_tx_program), PIN_OUT);
    multicore_launch_core1(core1_main);
    busy_ch = dma_claim_unused_channel(true);
    time_init();
    card_mount(true);
    set_profile(0);

    static xsp_rx_t rx;
    xsp_rx_init(&rx, 1, NULL, 0, &st_up);
    char line[80];
    int ll = 0;
    bool btn_was = false;

    uint32_t last_req = 0;
    for (;;) {
        // the console
        uint32_t ns;
        while (rx_half(&ns, NULL))
            if (xsp_rx_feed(&rx, ns) && rx.type == XSP_T_REQUEST) {
                handle_request(&rx);
                xsp_rx_reset(&rx);
                last_req = to_ms_since_boot(get_absolute_time());
            }

        // the card: writes go out after 2 s without a request; the LED is on
        // while a file is open for writing
        led(card_idle(to_ms_since_boot(get_absolute_time()) - last_req));

        // the button: a sweep
        bool btn = !gpio_get(PIN_BTN);
        if (btn && !btn_was) {
            sleep_ms(20);
            printf("button: playing the sweep\n");
            play_sweep(false);
            rx_flush();
        }
        btn_was = btn;

        // the command line
        int c = getchar_timeout_us(0);
        if (c == PICO_ERROR_TIMEOUT) continue;
        if (c == '\r' || c == '\n') {
            putchar('\n');
            line[ll] = 0;
            ll = 0;
            command(line);
            rx_flush();
            xsp_rx_reset(&rx);
            printf("> ");
        } else if ((c == 8 || c == 127) && ll) {
            ll--;
            printf("\b \b");
        } else if (c >= ' ' && ll < (int)sizeof line - 1) {
            line[ll++] = (char)c;
            putchar(c);
        }
    }
}
