# XS-1: external storage on the tape jacks

**Status: the firmware builds; nothing has been tried on hardware yet.**
This is XS-1's spec: the hardware and its protocol, XSP. The firmware is in
[`firmware/xs1/`](firmware/xs1/), the downloads and the wiring guide are on
the [front page](README.md). The console's side is in Ninten-dos 32 (the
repo's `beta` branch): `jacktest`, `xs`, and the `D:\` drive.

XS-1 is a small board of its own (a Raspberry Pi Pico and a microSD card)
that plugs into the Family BASIC keyboard's **data recorder jacks** with two
audio cables, where the tape recorder would go. Nothing is wired to the
console, the expansion port or the nesp32. Ninten-dos 32 sends it commands
(list, open, read, write, delete) as a tone on the SAVE jack, and XS-1 looks
the file up on its card and plays the answer back into the LOAD jack.

It has **its own protocol, XSP** (sections 3 and 4), made for this link: a
storage device that answers with exact edges from a timer, rather than audio
from a phone or a tape. It doesn't use the tape format or `vidin`'s.

Earlier versions of this spec are in this branch's history: the
expansion-port design (`fb9e774`) and a tape-jack design built on `vidin`'s
signal (`fd299cb`).

[![XS-1 wiring: the whole schematic](wiring.png)](wiring.png)

## Contents

1. [What the jacks give us](#1-what-the-jacks-give-us)
2. [Hardware](#2-hardware)
3. [XSP: the signal](#3-xsp-the-signal)
4. [XSP: packets](#4-xsp-packets)
5. [A session](#5-a-session)
6. [Commands](#6-commands)
7. [The card](#7-the-card)
8. [Ninten-dos 32 side](#8-ninten-dos-32-side)
9. [Firmware outline](#9-firmware-outline)
10. [Bring-up and tests](#10-bring-up-and-tests)
11. [Open questions](#11-open-questions)

## 1. What the jacks give us

| Jack | Console side | Direction |
|---|---|---|
| SAVE | `$4016` bit 0 (OUT0) written as a level, out through the keyboard's tape circuit | console → XS-1 ("up") |
| LOAD | in through the keyboard's tape circuit: high-passed at about 800 Hz, turned into a level, read on `$4016` bit 1 while bit 2 is 1 | XS-1 → console ("down") |

What that means for the design:

* **Half duplex.** One cable each way, but the console can't time an
  incoming signal while it is writing one, so the two take turns.
* **Edges, not levels.** The LOAD input is AC-coupled, so a level that
  stays put fades away. Bits are carried by the time between edges, and no
  gap between edges is long enough to fade (section 3).
* **`$4016` bit 2 stays 1 for the whole session.** On a real keyboard,
  switching the recorder input off and on again leaves it reading wrong for
  about a millisecond while the capacitor recharges. Emulators don't show
  this. NESOS v1.10 fixed `vidin`, `tload` and `CLOAD` for it: the B-button
  check strobes the pad with `$05` / `$04` instead of `$01` / `$00`, and
  only every 16th time. **Ninten-dos 32 still has v1.7's `tape_cancel`**,
  which writes `$01` then `$00`, so its `tload` is likely to miss on a real
  keyboard until that fix is brought over (section 8).
* **OUT0 is shared.** It is also the controller latch and the nesp32's
  serial line, so the SAVE jack carries pad strobes and nesp32 traffic all
  the time. XS-1 only takes a packet that starts with a preamble, a sync and
  a good header. The nesp32 sees a request as noise, the same as it sees
  `tsave`.
* **The console counts cycles.** Like `tsave` and `tload`, the driver keeps
  the NMI off while it sends or listens, so the task switcher, the screen
  updates and the clock wait. The clock is put right by the nesp32's resync
  once a minute.

What NESOS's video work has already measured on this link, which XSP is
sized from:

* The console's reader is the limit, not the audio: about 34 CPU cycles per
  timing step, plus its work after each edge.
* Tones up to about 16 kHz came through the keyboard's input circuit on
  real hardware (`linktest`).
* Steps of 68 CPU cycles or more (`vidin`'s Turbo, about 12,000 bit/s) are
  proven on hardware. 34-cycle steps (Half, about 24,000 bit/s) work in
  simulation, not yet on hardware.
* Nothing has been measured through the SAVE jack.

## 2. Hardware

The step-by-step build, with a schematic of each part and the checks to
make before powering up, is the **wiring guide**
([`downloads/XS-1-wiring-guide.pdf`](downloads/XS-1-wiring-guide.pdf)).
The parts here use its numbers.

### Parts

| Ref | Part | Why |
|---|---|---|
| U1 | Raspberry Pi Pico (RP2040), or a Pico 2 | its PIO measures incoming edges and makes outgoing ones to 8 ns, so XS-1 adds no timing wobble; USB for power and flashing |
| U2 | LM393 dual comparator, 8-pin DIP | turns the SAVE tone into clean edges for the Pico. Powered from USB's 5 V, so the 1.65 V bias is well inside its input range; its open-collector output is pulled up to 3.3 V, so the Pico never sees more |
| J1, J2 | 3.5 mm mono jacks (or cables wired straight in) | SAVE in, LOAD out |
| J3 | microSD breakout (SPI) | the storage |
| C1, C2 | 1 µF | block DC: SAVE in, LOAD out |
| C3 | 1 µF | steadies the comparator's reference |
| C4 | 100 nF | U2's supply |
| R1, R2 | 100 kΩ | bias the SAVE signal to 1.65 V |
| R3, R4 | 100 kΩ | the comparator's reference, 1.65 V |
| R5 | 1 MΩ | hysteresis, so noise doesn't make extra edges |
| R6 | 4.7 kΩ | U2's output pulled up to 3.3 V |
| R7, R8 | 3.3 kΩ, 1 kΩ | divide the Pico's 3.3 V edges to about 0.8 V p-p for LOAD, about what a phone's headphone output gives (2.2 kΩ for R7 gives about 1 V) |
| R9, R10 | 10 kΩ | pull-ups on the card's DO and CS, if the breakout has none |
| SW1 | push button | starts a `jacktest` sweep (section 10) |
| D | the Pico's LED | on while a file is open for writing |
| S1 | DPDT switch, two more jacks | optional: hand the jacks to a real data recorder instead |

An MCP6561 (3.3 V, push-pull, SOT-23) works in U2's place on an adapter
board: power it from 3.3 V and leave out R6.

### Pins

| Signal | Pico pin | GPIO |
|---|---|---|
| SAVE edges in (U2 pin 1) | 4 | GP2 |
| LOAD edges out (to R7) | 5 | GP3 |
| button SW1 (to GND) | 20 | GP15 |
| card DO (MISO) | 21 | GP16 |
| card CS | 22 | GP17 |
| card SCK | 24 | GP18 |
| card DI (MOSI) | 25 | GP19 |
| 3.3 V out (R1, R3, R6, the card) | 36 | 3V3(OUT) |
| 5 V from USB (U2) | 40 | VBUS |
| ground | 3, 8, 13, 18, 23, 28, 33, 38 | GND |
| LED | on the board | GP25 |

## 3. XSP: the signal

### Symbols: one half cycle, two bits

Every **half cycle** (the time from one edge to the next) carries 2 bits by
its length:

```text
half = B + k * D        k = 0, 1, 2, 3  (the 2 bits)
```

A byte is 4 halves, high bits first. Each half stands on its own, so it
doesn't matter which way up the signal arrives, and the reader never has to
pair halves.

All times are in **CPU cycles of the console**. XS-1 learns the console's
clock from the first packet's preamble, which the console times by counting
cycles (section 9), so the same numbers work on NTSC, PAL and Dendy.

### Down: XS-1 → console

The console times each half with a polling loop and turns the count into a
symbol with a table, so what limits B is the console's own work after each
edge:

| Half | Length | Why |
|---|---|---|
| halves 2, 3, 4 of a byte | B + kD | after the edge: look up the symbol, shift it into the byte, back to polling |
| half 1 of a byte | B + E + kD | E covers storing the byte before it and moving the pointer on |

XS-1's edges are exact, so all the margin is for the console's polling
granularity: a step D has to be well over one polling count. Two profiles,
picked in `HELLO`:

| Profile | B | E | D | Raw rate, NTSC | Status |
|---|---|---|---|---|---|
| **0, safe** | 128 | 48 | 68 | about 14,800 bit/s (1.8 KB/s) | the step proven on hardware; the default |
| **1, fast** | 96 | 32 | 40 | about 21,800 bit/s (2.7 KB/s) | a target: needs `jacktest` and the echo test on real hardware first |

(Rates from the average half, B + 1.5D, and E once a byte; about 7 % lower on
PAL.) The exact numbers are set during bring-up and written in this table;
XS-1 and the ROM both take them from the profile number.

### Up: console → XS-1

The console writes OUT0 with cycle-counted delays, as `tsave` does. Its own
work between edges is only fetching the next 2 bits, and the Pico can tell
edges apart to a fraction of a CPU cycle, so what limits this direction is
the keyboard's SAVE circuit. That **hasn't been measured**.

Until `jacktest out` measures it, the console sends with profile 0's
numbers. Each up packet carries a short training (4 halves of k = 0, 4 of
k = 3), so XS-1 reads it at whatever B and D the console chose, and a faster
up profile needs no change on XS-1's side.

### Preamble, sync, and the longest gap

| Part | Halves | Length of each |
|---|---|---|
| preamble | down: at least 32; up: at least 16 | P = 200 CPU cycles (a 4.5 kHz tone) |
| sync | 1 | 3P = 600 |
| guard | 1 | P |

The console finds a down packet by timing preamble halves and taking the
first half over 2P as the sync. The longest half anywhere in XSP is 600 CPU
cycles (about 0.34 ms), well inside what the input's 800 Hz high-pass keeps.

XS-1 also plays the preamble **while it is busy** reading the card, so the
console hears "still working", not silence.

## 4. XSP: packets

```text
preamble        down: 32+ halves of P, more while XS-1 is busy
                up:   16+ halves of P
sync, guard
training        up only: 4 halves of B, 4 of B + 3D
header          6 bytes
gap             4 halves of P (the console checks the header here)
payload         0-520 bytes
check           CRC-16, 2 bytes
tail            2 halves of P
```

### Header

| Byte | Contents |
|---|---|
| 0 | `$58` ("X") |
| 1 | type: `$51` request (up), `$52` reply (down) |
| 2 | sequence number: the console adds 1 per new request; XS-1 echoes it |
| 3, 4 | payload length, low then high (0–520) |
| 5 | header check: bytes 0–4 added, plus `$A5` |

### Check

CRC-16/CCITT (polynomial `$1021`, starting at `$FFFF`) over the header and
payload, high byte first. The console works it out after the packet from a
512-byte table: about 10 ms for a full block, none of it spent while timing
edges.

### Payloads

| Type | Payload |
|---|---|
| request | command (1), arguments (section 6) |
| reply | status (1), then the command's data |

XS-1 keeps its last reply. A request with the same sequence number as the
last one gets that reply again, so a `WRITE` that is resent is never done
twice.

### Status codes

| Code | Name | Meaning |
|---|---|---|
| `$00` | OK | |
| `$01` | NOCARD | no card, or the card can't be read |
| `$02` | NOTFOUND | no such file |
| `$03` | EXISTS | `CREATE` or `RENAME` onto a name in use |
| `$04` | FULL | card full, or the folder is |
| `$05` | BADHANDLE | handle not open |
| `$07` | BADCMD | unknown command or bad arguments |
| `$08` | IOERR | card error, or the card took longer than 250 ms |
| `$09` | READONLY | card locked, or file read-only |
| `$0A` | BADNAME | name doesn't fit 8.3 |

A request with a bad check gets no reply: the console's time limit covers
it, and it sends again.

## 5. A session

```mermaid
sequenceDiagram
    participant C as Console (6502)
    participant X as XS-1 (Pico)
    Note over C: NMI off, $4016 = $05 (input on), wait 2 ms
    C->>X: SAVE: preamble, sync, training, header, request, CRC
    Note over C: straight to listening, 300 ms limit
    X-->>C: LOAD: preamble while it works (busy)
    X-->>C: sync, header, gap, reply, CRC
    alt more blocks
        C->>X: next request
    else done
        Note over C: $4016 = OUT0_MARK, NMI on
    end
```

1. **Start.** The console turns the NMI off and writes `$05` to `$4016`:
   recorder input on, OUT0 high. It waits 2 ms for the input to settle.
   From here to the end of the session every `$4016` write keeps bit 2 set,
   including the B-button checks (`$05` / `$04`).
2. **Request.** The console sends one request packet on OUT0.
3. **Listen.** At once it starts timing halves on `$4016` bit 1. No
   preamble within 300 ms means XS-1 isn't there or the request was lost:
   send it again, up to 3 times.
4. **Busy.** XS-1 starts its preamble 0.2 ms after the request's tail and
   keeps it going while it reads the card, up to 250 ms; past that it
   replies `IOERR`.
5. **Reply.** A bad header, a lost edge or a bad CRC means the console sends
   the same request again with the same sequence number.
6. **Next or end.** For a multi-block copy the console goes straight on to
   the next request, the NMI still off. At the end it writes `OUT0_MARK` to
   `$4016` and turns the NMI back on.

**The NMI stays off for the whole session.** Ninten-dos 32's NMI reads the
pad with `$01` / `$00`, which would switch the input off between blocks,
and its nesp32 exchange toggles OUT0, which goes straight out of the SAVE
jack.

**XS-1 sends only when asked.** It never plays anything into LOAD on its own
(except a `jacktest` sweep from its button), so `tload` with a real recorder
behind S1 is unaffected.

### What a transfer costs

Worked out from the profiles above, not measured, with the request,
preambles and CRC included:

| | profile 0 | profile 1 |
|---|---|---|
| a 512-byte block (one program slot) from the card | about 0.33 s | about 0.25 s |
| the whole 4.5 KB `C:\` disk | about 3 s | about 2.2 s |

## 6. Commands

Names are 8.3, upper case, 11 bytes with no dot (`GAME    NXE`), as on the
disk. Offsets and sizes are little-endian, 3 bytes. A handle is one byte;
XS-1 keeps up to 4 open.

| Code | Command | Arguments | Reply data |
|---|---|---|---|
| `$01` | HELLO | XSP version (1), down profiles the ROM can read (bit mask) | XSP version, firmware version (2), flags (bit 0 card in, bit 1 locked), free KB (3), down profile from now on |
| `$02` | DIR | first entry (2) | up to 32 entries: name (11), size (3), attributes (1); none past the end |
| `$03` | STAT | name (11) | size (3), attributes (1), date (2, FAT format) |
| `$04` | OPEN | mode (0 read, 1 read/write), name (11) | handle (1), size (3) |
| `$05` | READ | handle, offset (3), count (2, up to 512) | the bytes (fewer at the end of the file) |
| `$06` | WRITE | handle, offset (3), data (up to 512 bytes) | new size (3) |
| `$07` | CLOSE | handle | none |
| `$08` | CREATE | size (3), name (11) | handle (1); the file is zero-filled to that size |
| `$09` | DELETE | name (11) | none |
| `$0A` | RENAME | old name (11), new name (11) | none |
| `$0B` | SETDATE | date (2), time (2), FAT format | none; the console sends its clock after `HELLO` so files get the right date |
| `$0C` | SWEEP | which (0 down, 1 up) | down: a reply, then XS-1 plays the `jacktest` sweep; up: XS-1 measures the sweep that follows and replies with its results |

`HELLO` is always sent and answered in profile 0. Its reply sets the down
profile for the rest of the session. A setting on the card
(`/ND32/XS1.CFG`) can hold XS-1 at profile 0 on a console where profile 1
loses packets.

Formatting and card folders are left out on purpose: the card is set up on
a PC.

## 7. The card

* FAT32 (or FAT16), formatted on a PC.
* XS-1 sees only the folder **`/ND32/`** and makes it if it isn't there.
  Anything else on the card is left alone.
* Long names and names that don't fit 8.3 aren't listed. Lower case on the
  card is fine: `game.nxe` is listed as `GAME.NXE`.
* Programs go on from a PC: copy `GAME.NXE` into `/ND32/`.
* Writes are written out on `CLOSE`, after 2 seconds without a request, and
  before a rename or delete; a pulled card loses its open handles. The LED
  is on while a file is open for writing: wait for it to go out before
  pulling the card or switching off.
* 4 handles at most: `OPEN` and `CREATE` answer `BADHANDLE` when all are in
  use.
* `/ND32/XS1.CFG` with `maxprofile=0` holds `HELLO` at profile 0.
* While the card works, XS-1 plays the preamble (section 5, step 4).

## 8. Ninten-dos 32 side

A sketch for the ROM work that comes later, not part of this branch:

* **Bring over NESOS v1.10's recorder-input fix first:** `tape_cancel`
  strobes with `$05` / `$04` and checks B only every 16th time. It matters
  for `tload` on its own, and XS-1's driver follows the same rule.
* **`jacktest`**, NESOS's `linktest` brought over and renamed, since it now
  tests the recorder jacks in both directions (section 10). It comes first:
  bring-up needs it before the driver exists.
* **The XSP driver (`xs.s`), new code:** the down reader (a half-timing
  loop, and count-to-symbol tables built from the profile's B, D and E),
  the up sender (cycle-counted halves, built like `tape_write`), and the
  CRC-16 table. Ninten-dos 32 keeps v1.7's code at v1.7's addresses, so this
  goes after it, like the other additions. Plan on 1.5–2 KB with the table.
* **A new drive, `D:\`.** `dir D:\` lists the card; `cp` copies between
  `C:\` and `D:\`; `run D:\NAME` loads an NXE program straight into a
  program slot (one 512-byte block). **`xs`** prints what `HELLO` says.
* No `HELLO` at boot: it would turn the NMI off on every boot, with or
  without XS-1. `D:\` says hello the first time it's used.
* The README and `RELEASE_NOTES.md` get a section once it's in a beta build.

## 9. Firmware outline

Pico C SDK (or Arduino-Pico), FatFs for the card.

* **PIO, receive:** times every edge on GP2 and pushes half-cycle lengths
  into a FIFO.
* **PIO, send:** takes half-cycle lengths and toggles GP3; DMA feeds it a
  whole packet.
* **Clock:** the console sends every preamble half as exactly P CPU cycles,
  so their average gives the console's clock. Down halves are made in that
  unit.
* **Core 0:** finds preambles and syncs, reads the training, header,
  payload and CRC, runs the command, builds the reply as a list of
  half-cycle lengths, and plays the preamble while the card is busy.
* **Core 1:** card work, so a slow write never stops the preamble.

## 10. Bring-up and tests

The link is tested with **`jacktest`**: NESOS's `linktest` (src/linktest.s,
v1.9 and later) brought over to Ninten-dos 32 and renamed, since it now
tests both jacks. It works as `linktest` does (each tone: the frequency
measured, skew, jitter, ok / poor / bad; B stops it), and gains a second
direction:

| Command | What plays the tones | What measures them |
|---|---|---|
| `jacktest` | XS-1 (`SWEEP` 0, or its button), or a phone as before, into LOAD | the console, as `linktest` did |
| `jacktest out` | the console, on OUT0 out of SAVE | XS-1 (`SWEEP` 1), which replies with its results, or sends them on USB serial before the reply path works |

The firmware in [`firmware/xs1/`](firmware/xs1/) runs these steps, with or
without a card in. It also answers six test-only commands (`$40`–`$45`:
ECHO, PATTERN, STATS, SETPROFILE, CLEARSTATS, TIME), listed in its README.

1. **Loopback on the bench.** GP3 through the output stage into the input
   stage: the Pico reads back its own packets.
2. **`jacktest` with XS-1 as the source.** The same sweep as the app's link
   test, but with exact edges, past 16 kHz. Its jitter column against the
   phone's shows how much room the console's reader has for profile 1.
3. **`jacktest out`.** The console → XS-1 limit, through the SAVE circuit.
   Sets the up timing.
4. **Echo.** XS-1 answers each request with its own payload. A test program
   sends thousands of patterned packets in each profile and counts losses
   each way. This sets the final B, D and E of both profiles.
5. **Card.** `HELLO`, `DIR`, then read a file put on the card from a PC and
   compare its CRC32.
6. **Write.** Write files of 1, 512, 513 and 4,608 bytes, check them on a
   PC.
7. **Stress.** Pull the card mid-write, reset the console mid-session, leave
   the nesp32 on port 2 the whole time: nothing should hang, and the nesp32
   should ignore what goes out on OUT0.

The emulator tests (`make test`) get a model of XS-1 that answers XSP at
`$4016`, so the driver can be tested before the board exists.

## 11. Open questions

* **Up speed**, until `jacktest out` measures it.
* **Profile 1's numbers**, until bring-up steps 2 and 4.
* **The name `jacktest`.** Easy to change before it's in a build.
* **Drive letter.** `D:\` is a placeholder.
* **Board.** Perfboard first, as the tape interface was.
