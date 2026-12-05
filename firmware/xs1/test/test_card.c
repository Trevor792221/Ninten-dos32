// Host tests for card.c: XSP's file commands on FatFs, on a FAT disk image
// in memory instead of a card.  The same FatFs as the board (the library's
// ff15 and ffconf.h).
//
//   make -C test        (after a cmake build has fetched the library, or
//                        with FATFS=/path/to/no-OS-FatFS-SD-SDIO-SPI-RPi-Pico/src)

#include "../card.h"
#include "../xsp.h"
#include "ff.h"
#include "diskio.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int fails;
#define CHECK(c, ...) do { if (!(c)) { fails++; printf("FAIL %s:%d: ", __FILE__, __LINE__); \
    printf(__VA_ARGS__); printf("\n"); } } while (0)

// ---- the "card": 8 MB in memory -------------------------------------------------
#define SECTORS 16384
static uint8_t disk[SECTORS * 512];
static bool present = true;
uint32_t test_ms;
static time_t clock_now;
static bool clock_running;

DSTATUS disk_initialize(BYTE pdrv) { (void)pdrv; return present ? 0 : STA_NOINIT; }
DSTATUS disk_status(BYTE pdrv) { (void)pdrv; return present ? 0 : STA_NOINIT; }
DRESULT disk_read(BYTE pdrv, BYTE *buf, LBA_t s, UINT n) {
    (void)pdrv;
    if (!present) return RES_NOTRDY;
    memcpy(buf, disk + s * 512, n * 512);
    return RES_OK;
}
DRESULT disk_write(BYTE pdrv, const BYTE *buf, LBA_t s, UINT n) {
    (void)pdrv;
    if (!present) return RES_NOTRDY;
    memcpy(disk + s * 512, buf, n * 512);
    return RES_OK;
}
DRESULT disk_ioctl(BYTE pdrv, BYTE cmd, void *buf) {
    (void)pdrv;
    if (!present) return RES_NOTRDY;
    if (cmd == GET_SECTOR_COUNT) *(LBA_t *)buf = SECTORS;
    if (cmd == GET_BLOCK_SIZE) *(DWORD *)buf = 1;
    return RES_OK;
}
void time_init(void) {}
bool aon_timer_is_running(void) { return clock_running; }
bool aon_timer_set_time(const struct timespec *ts) { clock_now = ts->tv_sec; return true; }
bool aon_timer_start(const struct timespec *ts) { clock_now = ts->tv_sec; clock_running = true; return true; }
DWORD get_fattime(void) {
    if (!clock_running) return 0;
    struct tm t;
    gmtime_r(&clock_now, &t);
    return (DWORD)(t.tm_year - 80) << 25 | (DWORD)(t.tm_mon + 1) << 21 | (DWORD)t.tm_mday << 16 |
           (DWORD)t.tm_hour << 11 | (DWORD)t.tm_min << 5 | (DWORD)(t.tm_sec / 2);
}

// ---- helpers --------------------------------------------------------------------
static uint8_t out[600];
static int out_len;

static uint8_t cmd(int c, const uint8_t *args, int n) {
    uint8_t p[600];
    p[0] = (uint8_t)c;
    memcpy(p + 1, args, (size_t)n);
    return card_command(p, n + 1, out, &out_len);
}

static void name11(uint8_t *p, const char *base, const char *ext) {
    memset(p, ' ', 11);
    memcpy(p, base, strlen(base));
    memcpy(p + 8, ext, strlen(ext));
}

static uint32_t get24(const uint8_t *p) { return p[0] | p[1] << 8 | (uint32_t)p[2] << 16; }

// A file put on the card "from a PC"
static void pc_file(const char *path, const char *text) {
    FIL f;
    UINT w;
    CHECK(f_open(&f, path, FA_CREATE_ALWAYS | FA_WRITE) == FR_OK, "pc_file %s", path);
    f_write(&f, text, (UINT)strlen(text), &w);
    f_close(&f);
}

int main(void) {
    // format the "card" (a PC would)
    static BYTE work[4096];
    MKFS_PARM opt = { FM_FAT, 0, 0, 0, 0 };
    CHECK(f_mkfs("", &opt, work, sizeof work) == FR_OK, "mkfs");

    // mount: makes /ND32
    CHECK(card_mount(true), "mount");
    CHECK(card_free_kb() > 7000, "free %u KB", (unsigned)card_free_kb());
    FILINFO fi;
    CHECK(f_stat("/ND32", &fi) == FR_OK && (fi.fattrib & AM_DIR), "/ND32 made");

    // files from a PC: one fits 8.3 in lower case, one doesn't, one is a folder
    pc_file("/ND32/game.nxe", "0123456789");
    pc_file("/ND32/A long name.txt", "x");
    f_mkdir("/ND32/SUB");
    pc_file("/README.TXT", "outside /ND32");

    uint8_t a[64], nm[11];

    // DIR: only GAME.NXE
    a[0] = a[1] = 0;
    CHECK(cmd(XSP_DIR, a, 2) == XSP_OK && out_len == 15, "DIR: %d bytes", out_len);
    name11(nm, "GAME", "NXE");
    CHECK(!memcmp(out, nm, 11) && get24(out + 11) == 10, "DIR entry");

    // CREATE, WRITE, READ, CLOSE
    uint8_t c[16];
    c[0] = 100; c[1] = 0; c[2] = 0;
    name11(c + 3, "NOTES", "");
    CHECK(cmd(XSP_CREATE, c, 14) == XSP_OK && out[0] == 0 && get24(out + 1) == 100, "CREATE");
    int hnd = out[0];
    uint8_t w[4 + 512];
    w[0] = (uint8_t)hnd; w[1] = 90; w[2] = 0; w[3] = 0;
    for (int i = 0; i < 512; i++) w[4 + i] = xsp_pattern(3, (uint16_t)i);
    CHECK(cmd(XSP_WRITE, w, 4 + 512) == XSP_OK && get24(out) == 602, "WRITE past 100: size %u",
          (unsigned)get24(out));
    uint8_t r[6] = { (uint8_t)hnd, 0, 0, 0, 0, 2 };        // READ 512 from 0
    CHECK(cmd(XSP_READ, r, 6) == XSP_OK && out_len == 512, "READ");
    int zeros = 1;
    for (int i = 0; i < 90; i++) zeros &= out[i] == 0;
    CHECK(zeros && !memcmp(out + 90, w + 4, 422), "READ: zeros, then what was written");
    r[1] = 0x58; r[2] = 0x02;                               // from 600: 2 bytes left
    CHECK(cmd(XSP_READ, r, 6) == XSP_OK && out_len == 2, "READ at the end: %d", out_len);
    r[1] = 0xFF; r[2] = 0x0F;                               // past the end
    CHECK(cmd(XSP_READ, r, 6) == XSP_OK && out_len == 0, "READ past the end");
    CHECK(cmd(XSP_CLOSE, (uint8_t[]){ (uint8_t)hnd }, 1) == XSP_OK, "CLOSE");
    CHECK(cmd(XSP_CLOSE, (uint8_t[]){ (uint8_t)hnd }, 1) == XSP_BADHANDLE, "CLOSE again");
    CHECK(cmd(XSP_CREATE, c, 14) == XSP_EXISTS, "CREATE onto a name in use");

    // STAT, with SETDATE's date on it
    uint8_t o[12] = { 1 };
    name11(o + 1, "NOTES", "");
    CHECK(cmd(XSP_STAT, o + 1, 11) == XSP_OK && get24(out) == 602, "STAT size");

    // OPEN read-only, WRITE refused; read/write works
    o[0] = 0;
    CHECK(cmd(XSP_OPEN, o, 12) == XSP_OK, "OPEN read");
    w[0] = out[0];
    CHECK(cmd(XSP_WRITE, w, 8) == XSP_READONLY, "WRITE to a file opened to read");
    cmd(XSP_CLOSE, w, 1);
    o[0] = 1;
    CHECK(cmd(XSP_OPEN, o, 12) == XSP_OK && get24(out + 1) == 602, "OPEN read/write");
    cmd(XSP_CLOSE, out, 1);

    // names
    name11(o + 1, "NOPE", "");
    o[0] = 0;
    CHECK(cmd(XSP_OPEN, o, 12) == XSP_NOTFOUND, "OPEN a missing file");
    memcpy(o + 1, "BAD NAME   ", 11);
    CHECK(cmd(XSP_OPEN, o, 12) == XSP_BADNAME, "a name with a gap");
    memcpy(o + 1, "lower      ", 11);
    CHECK(cmd(XSP_OPEN, o, 12) == XSP_BADNAME, "a lower-case name");
    name11(o + 1, "GAME", "NXE");
    CHECK(cmd(XSP_OPEN, o, 12) == XSP_OK && get24(out + 1) == 10, "GAME.NXE, made as game.nxe");
    cmd(XSP_CLOSE, out, 1);

    // 4 handles at most
    o[0] = 0;
    int opened = 0;
    for (int i = 0; i < 5; i++) opened += cmd(XSP_OPEN, o, 12) == XSP_OK;
    CHECK(opened == 4, "4 handles, then BADHANDLE (%d)", opened);
    for (int i = 0; i < 4; i++) cmd(XSP_CLOSE, (uint8_t[]){ (uint8_t)i }, 1);

    // RENAME, DELETE
    uint8_t rn[22];
    name11(rn, "NOTES", "");
    name11(rn + 11, "NOTES", "OLD");
    CHECK(cmd(XSP_RENAME, rn, 22) == XSP_OK, "RENAME");
    CHECK(cmd(XSP_RENAME, rn, 22) == XSP_NOTFOUND, "RENAME it again");
    name11(rn, "GAME", "NXE");
    CHECK(cmd(XSP_RENAME, rn, 22) == XSP_EXISTS, "RENAME onto a name in use");
    CHECK(cmd(XSP_DELETE, rn + 11, 11) == XSP_OK, "DELETE");
    CHECK(cmd(XSP_DELETE, rn + 11, 11) == XSP_NOTFOUND, "DELETE it again");

    // DIR past 32 files, in two replies
    for (int i = 0; i < 40; i++) {
        char p[24];
        snprintf(p, sizeof p, "/ND32/F%02d.DAT", i);
        pc_file(p, "abc");
    }
    a[0] = 0; a[1] = 0;
    CHECK(cmd(XSP_DIR, a, 2) == XSP_OK && out_len == 32 * 15, "DIR: 32 a reply");
    a[0] = 32;
    CHECK(cmd(XSP_DIR, a, 2) == XSP_OK && out_len == 9 * 15, "DIR from 32: %d", out_len / 15);

    // SETDATE: the files' times follow it
    uint16_t date = (uint16_t)((2026 - 1980) << 9 | 12 << 5 | 4), tm = (uint16_t)(13 << 11 | 58 << 5);
    card_set_date(date, tm);
    c[0] = 1; c[1] = 0; c[2] = 0;
    name11(c + 3, "DATED", "");
    cmd(XSP_CREATE, c, 14);
    cmd(XSP_CLOSE, out, 1);
    CHECK(cmd(XSP_STAT, c + 3, 11) == XSP_OK && (out[4] | out[5] << 8) == date,
          "SETDATE: the file's date %04X", out[4] | out[5] << 8);

    // writes wait until 2 s without a request
    c[0] = 0;
    name11(c + 3, "LATER", "");
    cmd(XSP_CREATE, c, 14);
    hnd = out[0];
    w[0] = (uint8_t)hnd; w[1] = w[2] = w[3] = 0;
    cmd(XSP_WRITE, w, 4 + 100);
    CHECK(card_idle(500), "LED on: a file open to write");
    f_stat("/ND32/LATER", &fi);
    CHECK(fi.fsize == 0, "not written out yet at 0.5 s (%u)", (unsigned)fi.fsize);
    card_idle(2000);
    f_stat("/ND32/LATER", &fi);
    CHECK(fi.fsize == 100, "written out after 2 s (%u)", (unsigned)fi.fsize);
    cmd(XSP_CLOSE, (uint8_t[]){ (uint8_t)hnd }, 1);
    CHECK(!card_idle(5000), "LED off: nothing open to write");

    // the card pulled: NOCARD, handles gone, mounted again once it's back
    o[0] = 0;
    name11(o + 1, "GAME", "NXE");
    cmd(XSP_OPEN, o, 12);
    hnd = out[0];
    present = false;
    r[0] = (uint8_t)hnd; r[1] = r[2] = r[3] = 0; r[4] = 10; r[5] = 0;
    uint8_t st = cmd(XSP_READ, r, 6);
    CHECK(st == XSP_NOCARD || st == XSP_IOERR, "READ with the card pulled: %02X", st);
    CHECK(!card_mounted(), "unmounted");
    CHECK(cmd(XSP_DIR, a, 2) == XSP_NOCARD, "NOCARD while it's out");
    present = true;
    test_ms += 2500;                                        // looked for every 2 s
    CHECK(cmd(XSP_READ, r, 6) == XSP_BADHANDLE, "its handle went with it");
    CHECK(card_mounted(), "mounted again");

    // XS1.CFG
    pc_file("/ND32/XS1.CFG", "maxprofile=0\n");
    present = false;
    cmd(XSP_DIR, a, 2);
    present = true;
    card_mount(true);
    CHECK(card_max_profile() == 0, "XS1.CFG: maxprofile=0");

    printf(fails ? "%d FAILED\n" : "all passed\n", fails);
    return fails != 0;
}
