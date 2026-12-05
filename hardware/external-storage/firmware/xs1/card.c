// XS-1's card: XSP's file commands on FatFs.  See card.h.
//
// Only the folder /ND32/ is used, and only names that fit 8.3.  Names come
// from the console as 11 bytes ("GAME    NXE"), upper case, no dot.

#include "card.h"
#include "xsp.h"

#include <stdio.h>
#include <string.h>
#include <time.h>

#include "pico/stdlib.h"
#include "pico/aon_timer.h"
#include "ff.h"
#include "my_rtc.h"

#define DIR_PATH   "/ND32"
#define CFG_PATH   "/ND32/XS1.CFG"
#define DIR_MAX    32               // entries in one DIR reply
#define RETRY_MS   2000             // a missing card is looked for this often
#define FLUSH_MS   2000             // writes wait this long for more

static FATFS fs;
static bool mounted;
static uint32_t last_try_ms;
static bool tried;
static int max_prof = -1;

static struct {
    bool open, writable, dirty;
    char name[13];                  // "GAME.NXE"
    FIL f;
} h[CARD_HANDLES];

// ---- names ----------------------------------------------------------------------

// A character a short (8.3) FAT name may have
static bool sfn_char(char c) {
    if (c >= 'A' && c <= 'Z') return true;
    if (c >= '0' && c <= '9') return true;
    return strchr("$%'-_@~`!(){}^#&", c) != NULL && c != 0;
}

// The console's 11 bytes -> "GAME.NXE".  False if it isn't a good name.
static bool name_from(const uint8_t *p, char *out) {
    int n = 0;
    for (int i = 0; i < 8 && p[i] != ' '; i++) {
        if (!sfn_char((char)p[i])) return false;
        out[n++] = (char)p[i];
    }
    if (!n) return false;
    for (int i = n; i < 8; i++) if (p[i] != ' ') return false;     // no gaps
    if (p[8] != ' ') {
        out[n++] = '.';
        for (int i = 8; i < 11 && p[i] != ' '; i++) {
            if (!sfn_char((char)p[i])) return false;
            out[n++] = (char)p[i];
        }
    }
    out[n] = 0;
    return true;
}

// A name from the card -> the console's 11 bytes.  False if it doesn't fit
// 8.3 (then it isn't listed).  Lower case is taken as upper.
static bool name_to(const char *s, uint8_t *out) {
    memset(out, ' ', 11);
    const char *dot = strrchr(s, '.');
    int base = dot ? (int)(dot - s) : (int)strlen(s);
    int ext = dot ? (int)strlen(dot + 1) : 0;
    if (base < 1 || base > 8 || ext > 3 || (dot && ext == 0)) return false;
    for (int i = 0; s[i]; i++) {
        if (s + i == dot) continue;
        char c = s[i];
        if (c >= 'a' && c <= 'z') c = (char)(c - 32);
        if (!sfn_char(c)) return false;
        if (i < base) out[i] = (uint8_t)c;
        else out[8 + (i - base - 1)] = (uint8_t)c;
    }
    return true;
}

static void path_of(const char *name, char *out) {
    snprintf(out, 24, DIR_PATH "/%s", name);
}

static void put24(uint8_t *p, uint32_t v) {
    if (v > 0xFFFFFF) v = 0xFFFFFF;
    p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); p[2] = (uint8_t)(v >> 16);
}

static uint32_t get24(const uint8_t *p) { return p[0] | p[1] << 8 | (uint32_t)p[2] << 16; }

// ---- mounting --------------------------------------------------------------------

static void read_cfg(void) {
    FIL f;
    char buf[64];
    UINT n = 0;
    max_prof = -1;
    if (f_open(&f, CFG_PATH, FA_READ) != FR_OK) return;
    if (f_read(&f, buf, sizeof buf - 1, &n) == FR_OK) {
        buf[n] = 0;
        const char *m = strstr(buf, "maxprofile=");
        if (m && (m[11] == '0' || m[11] == '1')) max_prof = m[11] - '0';
    }
    f_close(&f);
}

static void lost_card(void) {
    for (int i = 0; i < CARD_HANDLES; i++) h[i].open = false;
    if (mounted) f_unmount("");
    mounted = false;
    last_try_ms = to_ms_since_boot(get_absolute_time());
    tried = true;
}

bool card_mount(bool now) {
    if (mounted) return true;
    uint32_t t = to_ms_since_boot(get_absolute_time());
    if (!now && tried && t - last_try_ms < RETRY_MS) return false;
    tried = true;
    last_try_ms = t;
    if (f_mount(&fs, "", 1) != FR_OK) {
        f_unmount("");
        return false;
    }
    FRESULT fr = f_mkdir(DIR_PATH);
    if (fr != FR_OK && fr != FR_EXIST) {
        f_unmount("");
        return false;
    }
    mounted = true;
    read_cfg();
    return true;
}

bool card_mounted(void) { return mounted; }
int card_max_profile(void) { return max_prof; }

uint32_t card_free_kb(void) {
    if (!mounted) return 0;
    DWORD clusters;
    FATFS *f;
    if (f_getfree("", &clusters, &f) != FR_OK) return 0;
    return (uint32_t)((uint64_t)clusters * f->csize * FF_MIN_SS / 1024);
}

// FatFs's result -> an XSP status.  A disk error unmounts the card.
static uint8_t status_of(FRESULT fr) {
    switch (fr) {
    case FR_OK: return XSP_OK;
    case FR_NO_FILE: case FR_NO_PATH: return XSP_NOTFOUND;
    case FR_EXIST: return XSP_EXISTS;
    case FR_DENIED: return XSP_FULL;
    case FR_WRITE_PROTECTED: return XSP_READONLY;
    case FR_INVALID_NAME: return XSP_BADNAME;
    case FR_NOT_READY: case FR_NOT_ENABLED: case FR_NO_FILESYSTEM:
        lost_card();
        return XSP_NOCARD;
    default:
        lost_card();
        return XSP_IOERR;
    }
}

// ---- the commands ------------------------------------------------------------------

static uint8_t cmd_dir(const uint8_t *a, int n, uint8_t *out, int *len) {
    int first = n >= 2 ? (a[0] | a[1] << 8) : 0, seen = 0, k = 0;
    DIR d;
    FILINFO fi;
    FRESULT fr = f_opendir(&d, DIR_PATH);
    if (fr != FR_OK) return status_of(fr);
    while (k < DIR_MAX && (fr = f_readdir(&d, &fi)) == FR_OK && fi.fname[0]) {
        uint8_t nm[11];
        if (fi.fattrib & (AM_DIR | AM_HID | AM_SYS)) continue;
        if (!name_to(fi.fname, nm)) continue;
        if (seen++ < first) continue;
        uint8_t *e = out + 15 * k++;
        memcpy(e, nm, 11);
        put24(e + 11, (uint32_t)fi.fsize);
        e[14] = fi.fattrib;
    }
    f_closedir(&d);
    if (fr != FR_OK) return status_of(fr);
    *len = 15 * k;
    return XSP_OK;
}

static uint8_t cmd_stat(const uint8_t *a, int n, uint8_t *out, int *len) {
    char name[13], path[24];
    FILINFO fi;
    if (n < 11 || !name_from(a, name)) return XSP_BADNAME;
    path_of(name, path);
    FRESULT fr = f_stat(path, &fi);
    if (fr != FR_OK) return status_of(fr);
    if (fi.fattrib & AM_DIR) return XSP_NOTFOUND;
    put24(out, (uint32_t)fi.fsize);
    out[3] = fi.fattrib;
    out[4] = (uint8_t)fi.fdate;
    out[5] = (uint8_t)(fi.fdate >> 8);
    *len = 6;
    return XSP_OK;
}

static int free_handle(void) {
    for (int i = 0; i < CARD_HANDLES; i++) if (!h[i].open) return i;
    return -1;
}

static uint8_t cmd_open(const uint8_t *a, int n, uint8_t *out, int *len, bool create) {
    char name[13], path[24];
    uint32_t size = 0;
    const uint8_t *nm = a + 1;
    if (create) {                       // CREATE: size (3), name (11)
        if (n < 14) return XSP_BADCMD;
        size = get24(a);
        nm = a + 3;
    } else if (n < 12 || a[0] > 1) {    // OPEN: mode (1), name (11)
        return XSP_BADCMD;
    }
    if (!name_from(nm, name)) return XSP_BADNAME;
    int i = free_handle();
    if (i < 0) return XSP_BADHANDLE;    // all 4 handles in use
    path_of(name, path);
    BYTE mode = create ? (FA_CREATE_NEW | FA_READ | FA_WRITE)
                       : (a[0] ? FA_READ | FA_WRITE : FA_READ);
    FRESULT fr = f_open(&h[i].f, path, mode);
    if (fr != FR_OK) return status_of(fr);
    if (create) {                       // zero-filled to its size
        static const uint8_t zero[512];
        uint32_t left = size;
        while (left && fr == FR_OK) {
            UINT w, want = left > sizeof zero ? sizeof zero : left;
            fr = f_write(&h[i].f, zero, want, &w);
            if (fr == FR_OK && w < want) { f_close(&h[i].f); f_unlink(path); return XSP_FULL; }
            left -= want;
        }
        if (fr == FR_OK) fr = f_lseek(&h[i].f, 0);
        if (fr == FR_OK) fr = f_sync(&h[i].f);
        if (fr != FR_OK) { f_close(&h[i].f); return status_of(fr); }
    }
    h[i].open = true;
    h[i].writable = create || a[0];
    h[i].dirty = false;
    strcpy(h[i].name, name);
    out[0] = (uint8_t)i;
    put24(out + 1, (uint32_t)f_size(&h[i].f));
    *len = 4;
    return XSP_OK;
}

static uint8_t cmd_read(const uint8_t *a, int n, uint8_t *out, int *len) {
    if (n < 6 || a[0] >= CARD_HANDLES || !h[a[0]].open) return XSP_BADHANDLE;
    FIL *f = &h[a[0]].f;
    uint32_t off = get24(a + 1);
    UINT count = a[4] | a[5] << 8, got = 0;
    if (count > 512) count = 512;
    FRESULT fr = FR_OK;
    if (off < f_size(f)) {
        fr = f_lseek(f, off);
        if (fr == FR_OK) fr = f_read(f, out, count, &got);
    }
    if (fr != FR_OK) return status_of(fr);
    *len = (int)got;
    return XSP_OK;
}

static uint8_t cmd_write(const uint8_t *a, int n, uint8_t *out, int *len) {
    if (n < 4 || a[0] >= CARD_HANDLES || !h[a[0]].open) return XSP_BADHANDLE;
    if (!h[a[0]].writable) return XSP_READONLY;
    FIL *f = &h[a[0]].f;
    uint32_t off = get24(a + 1);
    UINT want = (UINT)(n - 4), w;
    FRESULT fr = FR_OK;
    if (off > f_size(f)) {              // past the end: zeros up to it
        static const uint8_t zero[512];
        fr = f_lseek(f, f_size(f));
        while (fr == FR_OK && f_tell(f) < off) {
            UINT z = off - f_tell(f) > sizeof zero ? sizeof zero : off - f_tell(f);
            fr = f_write(f, zero, z, &w);
            if (fr == FR_OK && w < z) return XSP_FULL;
        }
    }
    if (fr == FR_OK) fr = f_lseek(f, off);
    if (fr == FR_OK) fr = f_write(f, a + 4, want, &w);
    if (fr != FR_OK) return status_of(fr);
    h[a[0]].dirty = true;
    if (w < want) return XSP_FULL;
    put24(out, (uint32_t)f_size(f));
    *len = 3;
    return XSP_OK;
}

static uint8_t cmd_close(const uint8_t *a, int n) {
    if (n < 1 || a[0] >= CARD_HANDLES || !h[a[0]].open) return XSP_BADHANDLE;
    h[a[0]].open = false;
    return status_of(f_close(&h[a[0]].f));
}

// Close any handle on this name (before it's deleted or renamed)
static void close_name(const char *name) {
    for (int i = 0; i < CARD_HANDLES; i++)
        if (h[i].open && !strcmp(h[i].name, name)) {
            f_close(&h[i].f);
            h[i].open = false;
        }
}

static uint8_t cmd_delete(const uint8_t *a, int n) {
    char name[13], path[24];
    if (n < 11 || !name_from(a, name)) return XSP_BADNAME;
    close_name(name);
    path_of(name, path);
    return status_of(f_unlink(path));
}

static uint8_t cmd_rename(const uint8_t *a, int n) {
    char from[13], to[13], pf[24], pt[24];
    if (n < 22 || !name_from(a, from) || !name_from(a + 11, to)) return XSP_BADNAME;
    close_name(from);
    path_of(from, pf);
    path_of(to, pt);
    return status_of(f_rename(pf, pt));
}

uint8_t card_command(const uint8_t *p, int n, uint8_t *out, int *out_len) {
    *out_len = 0;
    if (!card_mount(false)) return XSP_NOCARD;
    const uint8_t *a = p + 1;
    n--;
    switch (p[0]) {
    case XSP_DIR:    return cmd_dir(a, n, out, out_len);
    case XSP_STAT:   return cmd_stat(a, n, out, out_len);
    case XSP_OPEN:   return cmd_open(a, n, out, out_len, false);
    case XSP_CREATE: return cmd_open(a, n, out, out_len, true);
    case XSP_READ:   return cmd_read(a, n, out, out_len);
    case XSP_WRITE:  return cmd_write(a, n, out, out_len);
    case XSP_CLOSE:  return cmd_close(a, n);
    case XSP_DELETE: return cmd_delete(a, n);
    case XSP_RENAME: return cmd_rename(a, n);
    }
    return XSP_BADCMD;
}

// ---- time and writing ---------------------------------------------------------------

void card_set_date(uint16_t date, uint16_t time) {
    struct tm t = {
        .tm_year = 80 + (date >> 9), .tm_mon = ((date >> 5) & 15) - 1, .tm_mday = date & 31,
        .tm_hour = time >> 11, .tm_min = (time >> 5) & 63, .tm_sec = (time & 31) * 2,
    };
    struct timespec ts = { .tv_sec = mktime(&t), .tv_nsec = 0 };
    time_init();
    if (aon_timer_is_running()) aon_timer_set_time(&ts);
    else aon_timer_start(&ts);
}

bool card_idle(uint32_t ms_since_request) {
    bool busy = false;
    for (int i = 0; i < CARD_HANDLES; i++) {
        if (!h[i].open) continue;
        if (h[i].dirty && ms_since_request >= FLUSH_MS) {
            if (f_sync(&h[i].f) == FR_OK) h[i].dirty = false;
            else { lost_card(); return false; }
        }
        if (h[i].writable) busy = true;
    }
    return busy;
}

// ---- the command line -------------------------------------------------------------

void card_print(void) {
    if (!card_mount(true)) {
        printf("no card (or it can't be read)\n");
        return;
    }
    int open = 0;
    for (int i = 0; i < CARD_HANDLES; i++) open += h[i].open;
    printf("card mounted: %lu KB free, %d file%s open", (unsigned long)card_free_kb(),
           open, open == 1 ? "" : "s");
    if (max_prof >= 0) printf(", XS1.CFG: maxprofile=%d", max_prof);
    printf("\n");
}

void card_list(void) {
    if (!card_mount(true)) {
        printf("no card\n");
        return;
    }
    DIR d;
    FILINFO fi;
    int n = 0;
    if (f_opendir(&d, DIR_PATH) != FR_OK) return;
    printf(DIR_PATH "/\n");
    while (f_readdir(&d, &fi) == FR_OK && fi.fname[0]) {
        uint8_t nm[11];
        bool shown = !(fi.fattrib & (AM_DIR | AM_HID | AM_SYS)) && name_to(fi.fname, nm);
        printf("  %-14s %8lu%s\n", fi.fname, (unsigned long)fi.fsize,
               shown ? "" : "  (not listed: not 8.3)");
        n += shown;
    }
    f_closedir(&d);
    printf("%d file%s the console sees\n", n, n == 1 ? "" : "s");
}
