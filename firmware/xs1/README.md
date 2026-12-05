# XS-1 firmware

Ready to flash: [`downloads/`](../../downloads/) on this branch has the
`.uf2` for a Pico and a Pico 2. How to build the board is in the
[wiring guide](../../downloads/XS-1-wiring-guide.pdf).

Firmware for XS-1's Raspberry Pi Pico. It speaks XSP (../../SPEC.md,
sections 3–6) on the tape jacks and keeps the console's files on a
**microSD card**, in its `/ND32/` folder. The **speed tests** are all still
here, and work with or without a card. A command line on USB serial runs
the tests that need no console program and shows what's on the card.

**Status:** builds for the Pico and the Pico 2 with no warnings in its own
files (Pico SDK 2.1.1, Arm GCC 14.2.1). Not yet run on a Pico. The host
tests in `test/` pass: the protocol code, and the file commands on a FAT
disk image in memory.

## Build and flash

Needs the [Pico SDK](https://github.com/raspberrypi/pico-sdk) (2.x, with its
`lib/tinyusb` submodule) and `arm-none-eabi-gcc`. The card's library,
carlk3's [no-OS-FatFS-SD-SDIO-SPI-RPi-Pico](https://github.com/carlk3/no-OS-FatFS-SD-SDIO-SPI-RPi-Pico)
(v3.6.2, with elm-chan's FatFs in it), is fetched by cmake.

```sh
cmake -B build -DPICO_SDK_FETCH_FROM_GIT=on     # or -DPICO_SDK_PATH=...
cmake --build build
```

With no network, give it a copy of the library:
`-DFATFS_PICO_PATH=/path/to/no-OS-FatFS-SD-SDIO-SPI-RPi-Pico`.

Hold BOOTSEL while plugging the Pico in, and copy `build/xs1.uf2` onto the
drive that appears. Then open its USB serial port in any terminal (115200,
though USB ignores the speed) and type `help`.

* **Pico W:** add `-DPICO_BOARD=pico_w`. Its LED isn't on a GPIO, so there's
  no LED; everything else is the same.
* **Pico 2:** add `-DPICO_BOARD=pico2`. The timing follows the system clock,
  whatever it is.

## The card

* **FAT32 or FAT16**, formatted on a PC. XS-1 makes `/ND32/` if it isn't
  there and leaves the rest of the card alone.
* **Names:** only files in `/ND32/` whose names fit 8.3 are listed and can be
  opened (`GAME.NXE`; lower case on the card is fine, the console sees upper
  case). Folders, and names that don't fit, are left out of `DIR`; `ls`
  shows them anyway, marked.
* **Wiring:** SPI0, GP16 MISO, GP17 CS, GP18 SCK, GP19 MOSI, at 12.5 MHz
  (`hw_config.c`). A bare 3.3 V microSD module, from the Pico's 3V3 pin. No
  card-detect pin: a card is found by mounting it, at power-on, on every
  `HELLO`, and every 2 seconds when a file command finds none.
* **Writes** go to the card's buffers at once and are written out after 2
  seconds without a request, on `CLOSE`, and before a rename or delete. The
  LED is on while a file is open for writing: wait for it to go out before
  pulling the card or the power.
* **Pulled out:** the next file command answers `NOCARD`, the open handles
  are gone, and the card is mounted again when it's back.
* **`/ND32/XS1.CFG`**, a text file: `maxprofile=0` stops `HELLO` from picking
  profile 1 on a console where it loses packets.
* **While the card works**, XS-1 plays preamble halves on LOAD (a DMA
  channel feeding the PIO), so the console hears "busy" instead of silence
  and doesn't time out. The reply follows on straight after.
* **Dates:** `SETDATE` sets the Pico's clock, and new and written files get
  that date and time.

## Wiring

As `../../wiring.svg`: the comparator stage from the SAVE jack into **GP2**,
**GP3** through the divider and capacitor into the LOAD jack, a button from
**GP15** to GND, and the microSD module on SPI0. Powered from USB.

For the bench test (`loop`): on a built board, a 3.5 mm cable from J2 (LOAD
out) into J1 (SAVE in), through both stages. On a bare Pico with nothing
else wired, a wire from GP3 to GP2. Never wire GP3 to GP2 on a built board:
GP2 is driven by the comparator.

## Commands

| Command | What it does |
|---|---|
| `status` | down timing, the console's clock, and the counters |
| `profile 0` / `profile 1` | down timing from the table in `xsp.c` |
| `profile B E D` | any down timing, in the console's CPU cycles |
| `maxprofile 0` / `1` | the fastest profile `HELLO` may pick |
| `clock ntsc` / `pal` / *Hz* | the console's clock for down timing; every request sets it again from the console's preamble |
| `sweep` / `sweep wide` | plays the jacktest tone sweep into LOAD: `linktest`'s tones, 500 Hz–11 kHz, and with `wide` 13, 16, 19 and 22 kHz too |
| `measure` | times a tone sweep on SAVE and prints each tone's frequency, skew and jitter, rated as `linktest` does |
| `stream` *N* *MS* | plays *N* pattern packets (512 bytes each, sequence 0, 1, 2 …), *MS* ms apart, for a console that only reads |
| `loop` *N* | loopback: *N* 512-byte packets each way, J2 cabled to J1 (or a bare Pico's GP3 wired to GP2), decoded on the Pico |
| `raw` | prints every half cycle heard on SAVE, in µs |
| `clear` | zeroes the counters |
| `card` | mounts the card if it can, and shows the free space |
| `ls` | what's in `/ND32/`, and which files the console sees |

The button plays `sweep`. Between commands, XSP requests from the console are
answered all the time; each one is printed.

## XSP requests it answers

The protocol's own commands (README section 6), and six for testing:

| Code | Command | Arguments | Reply data |
|---|---|---|---|
| `$01` | HELLO | as the spec | as the spec: flags bit 0 = card in, free KB, the profile |
| `$0C` | SWEEP | bit 0: 0 = XS-1 plays the sweep, 1 = XS-1 measures the console's; bit 1: wide | a reply at once; for 1, a second reply after the sweep: tone count, then per tone Hz (2), skew (2), jitter (2), the last two in 0.1 % |
| `$40` | ECHO | anything | the same bytes back |
| `$41` | PATTERN | seed (1), count (2, up to 519) | `count` pattern bytes: start at `seed`, add 37 each byte, and 1 more at byte 256 |
| `$42` | STATS | none | 11 counters, 4 bytes each: halves, preambles, syncs, guard lost, training bad, symbol lost, header bad, gap lost, CRC bad, good packets, packets sent |
| `$43` | SETPROFILE | B, E, D (2 bytes each, CPU cycles) | none; replies in the old timing, then uses the new one |
| `$44` | CLEARSTATS | none | none |
| `$45` | TIME | none | XS-1's clock in µs (4 bytes): Ninten-dos 32's `xs speed` and `xs echo` time themselves with it |
| `$02`–`$0A` | the file commands | as the spec | as the spec, on the card (`card.c`); `NOCARD` with none in |
| `$0B` | SETDATE | date, time (FAT) | none; the Pico's clock, for the files' dates |

## What can be tested today

1. **`loop`, on the bench.** A cable from J2 to J1. Checks the firmware, the
   PIO timing and both stages, with no console.
2. **`sweep` into NESOS `linktest`.** NESOS v1.9 and later have `linktest` on
   the console now. Run it, then `sweep` (or press the button): the same
   tones as the app's link test, but with exact edges. Compare the jitter
   column with the phone's. `sweep wide` goes past 11 kHz.
3. **`measure` with NESOS `tsave`.** Run `measure`, then save anything with
   `tsave` on the console. The tape format's 1 and 2 kHz tones come out of
   the SAVE jack: a first look at that circuit, before `jacktest out` exists.

With Ninten-dos 32 build 15 or later on the console (its `jacktest` and
`xs` commands):

4. **`jacktest`**: the console asks XS-1 to play the sweep and times it,
   with no button or phone. **`jacktest out`**: the console plays the sweep
   on SAVE and prints what XS-1 measured.
5. **`xs`**, then **`xs speed`** (512-byte blocks from XS-1) and **`xs echo`**
   (there and back): good and bad blocks, and bytes a second.
6. **`xs profile 1`** or **`xs profile B E D`** to try faster timings without
   reflashing, **`xs up B D`** for the console's own, and **`xs stats`** to
   see what XS-1 lost.
7. **`stream`** here with **`xs stream`** on the console: the console only
   reads.

With a card in:

8. **`card`** and **`ls`** here; **`xs`** on the console says `card in` and
   the free space.
9. The file commands need Ninten-dos 32's `D:\` drive, which isn't written
   yet. Until then they're tested on the host (`test/test_card.c`).

## Files

| File | |
|---|---|
| `main.c` | the Pico side: PIO, the command line, answering requests, sweeps, the busy preamble |
| `card.c`, `card.h` | the file commands on FatFs, in `/ND32/`: names, handles, writing out, the card pulled |
| `hw_config.c` | the microSD socket's pins, for the library |
| `xsp.c`, `xsp.h` | XSP itself: sending, receiving, CRC. No SDK, so the host tests use it too |
| `edges.pio` | `edge_rx` times each half cycle on GP2 (16 ns steps); `edge_tx` makes half cycles on GP3 (8 ns steps) |
| `test/` | host tests, `make -C test`: `test_xsp` (the protocol) and `test_card` (the file commands on a FAT image in memory, with the same FatFs) |
