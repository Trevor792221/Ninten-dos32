# XS-1 speed test firmware

Firmware for the XS-1's Raspberry Pi Pico that tests the link **without the
SD card**. It speaks XSP (../../README.md, sections 3–6) and answers every
request except the file commands, which reply `NOCARD`. It also has a command
line on USB serial for the tests that need no console program.

**Status:** not yet run on a Pico, and not yet compiled for one: the ARM
compiler couldn't be downloaded where this was written. The XSP code
(`xsp.c`) passes its host tests (`test/`), the PIO programs (`edges.pio`)
assemble with the SDK's `pioasm`, and `main.c` was checked against stand-in
SDK headers. Expect a first build to need small fixes.

## Build and flash

Needs the [Pico SDK](https://github.com/raspberrypi/pico-sdk) (2.x) and
`arm-none-eabi-gcc`.

```sh
cmake -B build -DPICO_SDK_FETCH_FROM_GIT=on     # or set PICO_SDK_PATH
cmake --build build
```

Hold BOOTSEL while plugging the Pico in, and copy
`build/xs1_speedtest.uf2` onto the drive that appears. Then open its USB
serial port in any terminal (115200, though USB ignores the speed) and type
`help`.

* **Pico W:** add `-DPICO_BOARD=pico_w`. Its LED isn't on a GPIO, so there's
  no LED; everything else is the same.
* **Pico 2:** add `-DPICO_BOARD=pico2`. The timing follows the system clock,
  whatever it is.

## Wiring

As `../../wiring.svg`: the comparator stage from the SAVE jack into **GP2**,
**GP3** through the divider and capacitor into the LOAD jack, a button from
**GP15** to GND. Powered from USB. No SD card.

For the bench test (`loop`), a wire from GP3 to GP2 is enough: no console,
no stages.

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
| `loop` *N* | loopback: *N* 512-byte packets each way through a wire from GP3 to GP2, decoded on the Pico |
| `raw` | prints every half cycle heard on SAVE, in µs |
| `clear` | zeroes the counters |

The button plays `sweep`. Between commands, XSP requests from the console are
answered all the time; each one is printed.

## XSP requests it answers

The protocol's own commands (README section 6) plus five for testing:

| Code | Command | Arguments | Reply data |
|---|---|---|---|
| `$01` | HELLO | as the spec | as the spec; flags say no card |
| `$0C` | SWEEP | bit 0: 0 = XS-1 plays the sweep, 1 = XS-1 measures the console's; bit 1: wide | a reply at once; for 1, a second reply after the sweep: tone count, then per tone Hz (2), skew (2), jitter (2), the last two in 0.1 % |
| `$40` | ECHO | anything | the same bytes back |
| `$41` | PATTERN | seed (1), count (2, up to 519) | `count` pattern bytes: start at `seed`, add 37 each byte, and 1 more at byte 256 |
| `$42` | STATS | none | 11 counters, 4 bytes each: halves, preambles, syncs, guard lost, training bad, symbol lost, header bad, gap lost, CRC bad, good packets, packets sent |
| `$43` | SETPROFILE | B, E, D (2 bytes each, CPU cycles) | none; replies in the old timing, then uses the new one |
| `$44` | CLEARSTATS | none | none |
| `$45` | TIME | none | XS-1's clock in µs (4 bytes): Ninten-dos 32's `xs speed` and `xs echo` time themselves with it |
| `$02`–`$0A` | the file commands | | status `NOCARD` |

## What can be tested today

1. **`loop`, on the bench.** A wire from GP3 to GP2. Checks the firmware and
   the PIO timing, both profiles, with no console.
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

## Files

| File | |
|---|---|
| `main.c` | the Pico side: PIO, the command line, answering requests, sweeps |
| `xsp.c`, `xsp.h` | XSP itself: sending, receiving, CRC. No SDK, so the host tests use it too |
| `edges.pio` | `edge_rx` times each half cycle on GP2 (16 ns steps); `edge_tx` makes half cycles on GP3 (8 ns steps) |
| `test/` | host tests: `make -C test` |
