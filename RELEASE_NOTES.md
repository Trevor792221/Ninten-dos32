## Ninten-dos 32 beta 2

### Fixed

* **`kill 2` stopped the status-bar clock.** Task 2 is the clock's display
  task, so killing it froze the time on screen. (The time itself kept
  counting in the NMI, and came back on a reboot.) The system tasks 0, 1
  and 2 can't be killed now: `kill` says `task 2 is a system task` and
  leaves it running. `kill` takes 3-5.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `A5DB1324` |
| SHA-1 | `433632fb0a7344a400b8ada8b2de96e521e795ad` |

v1.7's code is still at its v1.7 addresses: this adds 3 same-size patches
to `kill` (16 in all, listed by `tools/check_v17.py`).

---

## Ninten-dos 32 beta 1

The first build of Ninten-dos 32: NESOS v1.7, with its clock set from a
[nesp32](https://github.com/Armitage64/nesp32) on controller port 2.

**Beta.** It runs in emulators and passes its tests. It hasn't been tried
on a real console or with a real nesp32 yet.

### New

* **The clock sets itself** from the nesp32's network time, a moment after
  power-on and every minute after that. Without a nesp32 it works as in
  NESOS v1.7.
* **BIOS: time zone** (UTC-12:00 to UTC+14:00, in 15-minute steps) and
  **summer time** (`off`, `on`, `US rule`, `EU rule`). They're kept in
  battery RAM, and the clock follows a change at once.
* **BIOS and `ver`** show the nesp32 link: `not found`, `asking...`,
  `no time yet`, `update it` or `time synced`.
* **`date`** prints the day, the date, the time, the zone and the link's
  state. (`help` doesn't list it yet: see below.)

### Changed

* `$4016` bit 0 (OUT0) now rests high, which the nesp32 needs. The
  controller is read without a separate strobe pulse. The Family BASIC
  keyboard is looked for 4 times a second and scanned only once it's found,
  so on a console without one there is no matrix scan at all. Detecting a
  keyboard now takes about 0.8 s after it's plugged in.
* The screens say NINTEN-DOS 32.

### Kept from v1.7

Every byte of v1.7's code is at its v1.7 address (NESOS v1.8 moved its code
and stopped booting on real consoles). The 13 patched spots (in beta 1) are listed by
`tools/check_v17.py`. That's also why `help` doesn't list `date`: listing it
would move v1.7's tables. NES-Diag, the Data Recorder, BASIC, the boot
screen, the BIOS and the power-on self test are all still here.

### Try first on hardware

1. Boot with nothing on port 2: the boot, the BIOS and `ver` (`nesp32 not
   found`) should look as in v1.7.
2. Boot with a nesp32 that's on Wi-Fi: its screen should show `ND32`, and the
   status bar clock should jump to UTC within a second or two. Then set the
   zone in the BIOS.
3. With a Family BASIC keyboard, check that typing still works, with and
   without the nesp32.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `475D1C3B` |
| SHA-1 | `86dd366cb02567485c43e8114fca4e8228af8885` |
