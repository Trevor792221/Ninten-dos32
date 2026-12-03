# XS-1: external storage on the tape jacks

**Status: draft spec, nothing built yet.** This branch
(`hardware/external-storage`) holds the hardware and protocol design. The
ROM side (a driver and a new drive in the shell) comes after the board has
been tried on a real console.

XS-1 is a small board of its own (a Raspberry Pi Pico and a microSD card)
that plugs into the Family BASIC keyboard's **data recorder jacks** with two
audio cables, where the tape recorder would go. Nothing is wired to the
console, the expansion port or the nesp32. Ninten-dos 32 sends it commands
(list, open, read, write, delete) as a tone on the SAVE jack, and XS-1 looks
the file up on its card and plays the answer back into the LOAD jack.

The signal back to the console is the one NESOS's `vidin` already reads on
real hardware (Turbo), or its faster Half signal once that has been proven.
XS-1 makes it from a timer instead of a sound card, so its edges are exact.

The first version of this spec put XS-1 on the expansion port's `$4016` /
`$4017` lines. It is in this branch's history (commit `fb9e774`).

![Wiring diagram](wiring.svg)

## Contents

1. [What the jacks give us](#1-what-the-jacks-give-us)
2. [Hardware](#2-hardware)
3. [Signals](#3-signals)
4. [A session](#4-a-session)
5. [Packets](#5-packets)
6. [Commands](#6-commands)
7. [The card](#7-the-card)
8. [Ninten-dos 32 side](#8-ninten-dos-32-side)
9. [Firmware outline](#9-firmware-outline)
10. [Bring-up and tests](#10-bring-up-and-tests)
11. [Open questions](#11-open-questions)

## 1. What the jacks give us

| Jack | Console side | Direction |
|---|---|---|
| SAVE | `$4016` bit 0 (OUT0) written as a level, out through the keyboard's tape circuit | console → XS-1 |
| LOAD | in through the keyboard's tape circuit: high-passed at about 800 Hz, turned into a level, read on `$4016` bit 1 while bit 2 is 1 | XS-1 → console |

What that means for the design:

* **Half duplex.** One cable each way, but the console can't time an incoming
  signal while it is writing one, so the two take turns.
* **Edges, not levels.** The LOAD input is AC-coupled, so a level that stays
  put fades away. Everything is sent as whole square-wave cycles whose
  lengths carry the bits, as the tape format and `vidin` do. The console
  times half cycles and adds their halves, so a signal that arrives inverted
  or lopsided still reads right.
* **`$4016` bit 2 stays 1 for the whole session.** On a real keyboard,
  switching the recorder input off and on again leaves it reading wrong for
  about a millisecond while the capacitor recharges. Emulators don't show
  this. NESOS v1.10 fixed `vidin`, `tload` and `CLOAD` for it: the B-button
  check now strobes the pad with `$05` / `$04` instead of `$01` / `$00`, and
  only every 16th time. **Ninten-dos 32 still has v1.7's `tape_cancel`**,
  which writes `$01` then `$00`, so its `tload` is likely to miss on a real
  keyboard until that fix is brought over (section 8).
* **OUT0 is shared.** It is also the controller latch and the nesp32's
  serial line, so the SAVE jack carries pad strobes and nesp32 traffic all the
  time. XS-1 only takes a request that starts with a leader, a sync and a good
  header. The nesp32 sees a request as noise, the same as it sees `tsave`.
* **The console counts cycles.** Like `tsave`, `tload` and `vidin`, the
  driver keeps the NMI off while it sends or listens, so the task switcher,
  the screen updates and the clock wait. The clock is put right by the
  nesp32's resync once a minute.

## 2. Hardware

### Parts

| Ref | Part | Why |
|---|---|---|
| U1 | Raspberry Pi Pico (RP2040) | its PIO measures incoming edges and makes outgoing ones to 8 ns, so XS-1 adds no timing wobble; USB for power and flashing |
| U2 | MCP6561 comparator (3.3 V, push-pull) | turns the SAVE tone into clean edges for the Pico |
| J1, J2 | 3.5 mm jacks (or cables wired straight in) | SAVE in, LOAD out |
| J3 | microSD socket or module (SPI, 3.3 V) | the storage |
| C1, C2 | 1 µF | block DC both ways |
| R1, R2 | 100 kΩ | bias the SAVE signal to mid-supply |
| R5 | 1 MΩ | comparator hysteresis, so noise doesn't make extra edges |
| R3, R4 | 3.3 kΩ, 1 kΩ | divide the Pico's 3.3 V edges to about 0.8 V p-p for LOAD, about what a phone's headphone output gave `vidin` (2.2 kΩ for about 1 V) |
| SW1 | push button | optional: on its own, says hello on the LED; later, picks a file for plain `tload` (section 11) |
| D | the Pico's LED | on while a file is open for writing or a card write is pending |
| S1 | DPDT switch, two more jacks | optional: hand the jacks to a real data recorder instead |

The comparator's reference input sits at the same bias as the signal, through
100 kΩ and 1 µF, so the threshold follows the signal's middle. The microSD
module should be a bare 3.3 V one (or have its regulator bypassed), since it
runs from the Pico's 3V3 pin.

### Pins

| Signal | Pico |
|---|---|
| SAVE edges in (U2 out) | GP2 |
| LOAD edges out (to R3) | GP3 |
| SD MISO / CS / SCK / MOSI | GP16 / GP17 / GP18 / GP19 |
| button | GP15 (to GND, internal pull-up) |
| LED | GP25 (on the Pico) |
| power | USB (VBUS) |

## 3. Signals

### XS-1 → console: `vidin`'s modulation

What NESOS has measured (tools/vidstream.py makes the audio, src/vidin.s
reads it):

| Signal | Raw bit rate | Where it has worked |
|---|---|---|
| Fast | about 6,300 bit/s | real hardware |
| **Turbo** | about 12,000 bit/s (1.5 KB/s) | **real hardware**: video start to finish, 199 packets good, 5 lost |
| Half, 2-sample steps | about 17,500 bit/s | the emulator only (135 good, 0 bad); replaced |
| **Half**, 1-sample steps | about 24,000 bit/s at 48 kHz (3 KB/s) | simulated console (clean with ±3 CPU cycles of wobble per edge) and the emulator (0–6 % lost); **not tried on hardware** |

Higher audio sample rates don't make it faster: the limit is the console,
about 34 CPU cycles per step plus the reader's work after each edge. The link
test passed tones up to about 16 kHz on hardware, so the jack and the circuit
have room to spare.

XS-1 uses the same packet shape as `vidin` (leader, sync, training, header,
payload, Fletcher sum) and the same symbols, but it times each half cycle in
CPU cycles instead of rounding to audio samples:

* **Turbo:** first half at least 100 CPU cycles, second at least 64, step D
  at least 68, split between the halves (at PAL speed, the slowest). 2 bits
  a cycle.
* **Half:** each half on its own is B + kD (k = 0–3), 4 bits a cycle; first
  half B at least 90 CPU cycles, second at least 48, and D about 34
  (the 1-sample step at 48 kHz).
* **Leader and sync stay the Fast ones** (5.5 kHz leader, 1.6 kHz sync), so
  the console finds a packet the same way at every speed. A Half packet's
  sync is the 16-step one, as in `vidin`.
* The console learns B and D from each packet's training cycles, so it reads
  XS-1 at whatever speed XS-1 chooses, NTSC or PAL.

The Pico's edges have no audio chain behind them (no sound card, no
resampling, no lossy codec), which is the clean, wired, lossless connection
Half needs. XS-1 starts with Turbo, and `HELLO` (section 6) moves a session
to Half once bring-up shows it holds.

### Console → XS-1: the same symbols, sent on OUT0

The console writes OUT0 with cycle-counted delays, as `tsave` does, using the
Turbo symbols to start with. The Pico times every edge to well under a
microsecond, so it can read them without training; the training cycles are
sent anyway, so the console can pick its own B and D.

**This direction hasn't been measured.** The SAVE jack goes through the
keyboard's output circuit, which the link test didn't cover. `jacktest out`
(section 10) measures it: the console plays the tone sweep on OUT0 and XS-1
times it. Until then, plan on Turbo's rate.

### What a transfer costs

From the raw rates and the packet overheads above (128 Fast leader cycles,
training, header, a 0.18 ms leader cycle), for one 512-byte block, the size of
a program slot:

| | Turbo | Half |
|---|---|---|
| a 512-byte block from the card | about 0.4 s | about 0.2 s |
| the whole 4.5 KB `C:\` disk | about 4 s | about 2 s |

plus each request on the way out, which is a few bytes except for `WRITE`.
These are worked out, not measured. Storage packets are much longer than
video's, so less of the airtime goes to leaders than the 30–50 % video loses.

## 4. A session

```mermaid
sequenceDiagram
    participant C as Console (6502)
    participant X as XS-1 (Pico)
    Note over C: NMI off, $4016 = $05 (bit 2 on), wait 2 ms
    C->>X: SAVE: leader, sync, training, header, request, sum
    Note over C: straight to listening (vid_sync), 300 ms limit
    X-->>C: LOAD: leader while it works (busy)
    X-->>C: sync, training, leader, sync, header, leader, sync, reply, sum
    alt more blocks
        C->>X: next request
    else done
        Note over C: $4016 = OUT0_MARK, NMI on
    end
```

1. **Start.** The console turns the NMI off and writes `$05` to `$4016`:
   recorder input on, OUT0 high. It waits 2 ms for the input to settle. From
   here to the end of the session every `$4016` write keeps bit 2 set,
   including the B-button checks (`$05` / `$04`, as NESOS's `vid_cancel`).
2. **Request.** The console sends one request packet on OUT0 (section 5).
3. **Listen.** At once it starts hunting for a leader on `$4016` bit 1, the
   way `vid_sync` does. No leader within 300 ms means XS-1 isn't there, or the
   request was lost: send it again, up to 3 times.
4. **Busy.** XS-1 starts its leader as soon as the request checks out, and
   keeps it going while it reads the card. So the console calibrates while it
   waits, and a slow card costs leader time, not a timeout. XS-1 keeps the
   leader to 250 ms at most; past that it sends a reply with status
   `IOERR`.
5. **Reply.** One reply packet. A bad sum, or a lost sync or header, means
   the console sends the same request again with the same sequence number.
6. **Next or end.** For a multi-block copy the console goes straight on to
   the next request, with the NMI still off. At the end it writes `OUT0_MARK`
   to `$4016` and turns the NMI back on.

**The NMI stays off for the whole session.** Ninten-dos 32's NMI reads the pad
with `$01` / `$00`, which would switch the input off between blocks, and its
nesp32 exchange toggles OUT0, which goes straight out of the SAVE jack. The
4.5 KB disk takes a few seconds, which is no worse than `tload`.

**XS-1 sends only when asked.** It never plays anything into LOAD on its
own, so `tload` and `vidin` with a real recorder behind S1 are unaffected.

## 5. Packets

Both directions use `vidin`'s packet shape. Its header byte 0 is
`type << 4 | length high`; types 1–3 are video (setup, spans, end), so XS-1
uses 4 and 5.

```text
leader     64+ Fast cycles (console → XS-1: 16 are enough; the Pico
           doesn't need to calibrate)
sync, guard
training   4 cycles of the shortest symbol, 4 of the longest
leader     56 cycles (the console builds VTAB here: about 11,000 CPU cycles)
sync, guard
header     type << 4 | length high, length low, (the two added + $5A)
leader     6 cycles
sync, guard
payload    length bytes, then the Fletcher sum: lo = sum of the bytes,
           hi = sum of the running lo values
trailer    2 leader cycles
```

| Type | Direction | Payload |
|---|---|---|
| 4 | console → XS-1 | request: command, sequence number, arguments (section 6) |
| 5 | XS-1 → console | reply: status, sequence number, data |

The largest payload is `vidin`'s VMAX, 766 bytes: room for a 512-byte block
and its header bytes. XS-1 keeps its last reply, so a repeated request (same
sequence number) gets the same reply again and a `WRITE` is never done twice.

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

A request with a bad sum gets no reply at all: the console's 300 ms limit
covers it, and it sends again.

## 6. Commands

Names are 8.3, upper case, 11 bytes with no dot (`GAME    NXE`), as on the
disk. Offsets and sizes are little-endian, 3 bytes. A handle is one byte;
XS-1 keeps up to 4 open.

| Code | Command | Arguments | Reply data |
|---|---|---|---|
| `$01` | HELLO | protocol version (1), signals the ROM can read (bit 0 Turbo, bit 1 Half) | version, firmware version (2), flags (bit 0 card in, bit 1 locked), free KB (3), signal it will use from now on |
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

`HELLO` is always sent and answered in Turbo. Its reply says which signal XS-1
will answer in from then on; if Half turns out to lose packets on a given
console, a setting on the card (`/ND32/XS1.CFG`) holds XS-1 at Turbo.

Formatting and card folders are left out on purpose: the card is set up on a
PC.

## 7. The card

* FAT32 (or FAT16), formatted on a PC.
* XS-1 sees only the folder **`/ND32/`** and makes it if it isn't there.
  Anything else on the card is left alone.
* Long names and names that don't fit 8.3 aren't listed.
* Programs go on from a PC: copy `GAME.NXE` into `/ND32/`.
* Writes go to the card at once and a file is closed on `CLOSE`, after 2
  seconds without a request, and when the card is pulled. Wait for the LED to
  go out before switching off after a write.

## 8. Ninten-dos 32 side

A sketch for the ROM work that comes later, not part of this branch:

* **Bring over NESOS v1.10's recorder-input fix first:** `tape_cancel` strobes
  with `$05` / `$04` and checks B only every 16th time. It matters for
  `tload` on its own, and XS-1's driver is built on the same rule.
* **Bring over `vidin`'s reader** from NESOS (`vid_sync`, the training,
  `vid_table` / VTAB, the byte readers for Turbo and Half), without the
  picture code. Ninten-dos 32 is NESOS v1.7 and keeps v1.7's code at v1.7's
  addresses, so this goes in as new code after it, like the other additions.
* **`jacktest`**, NESOS's `linktest` brought over and renamed, since it now
  tests the recorder jacks in both directions (section 10). It is the first
  piece to bring over: bring-up needs it before the driver exists.
* **A sender** for OUT0, built like `tape_write`: cycle-counted halves from a
  table of symbol lengths.
* **A new drive, `D:\`.** `dir D:\` lists the card; `cp` copies between
  `C:\` and `D:\`; `run D:\NAME` loads an NXE program straight into a program
  slot (one 512-byte block). **`xs`** prints what `HELLO` says.
* `HELLO` once at boot is not a good idea here: it would turn the NMI off
  for up to a second on every boot, with or without XS-1. Instead `D:\` says
  hello the first time it's used.
* The README and `RELEASE_NOTES.md` get a section once it's in a beta build.

## 9. Firmware outline

Pico C SDK (or Arduino-Pico), FatFs for the card.

* **PIO, receive:** times every edge on GP2 against a 1 MHz count and pushes
  the half-cycle lengths into a FIFO.
* **PIO, send:** takes half-cycle lengths (in CPU-cycle units, converted to
  the PIO's clock) and toggles GP3. DMA keeps it fed for a whole packet.
* **Core 0:** finds leaders and syncs in the received halves, reads the
  training and the packet, checks the header and the sum, runs the command,
  then builds the reply as a list of half-cycle lengths. It drives the leader
  while the card is busy.
* **Core 1:** card work, so a slow write never stops the leader.
* **CPU clock:** XS-1 times its symbols for a PAL console's slower clock, as
  `vidstream.py` does, so one setting works on every console. From a request's
  training it can tell NTSC from PAL and tighten them later.

## 10. Bring-up and tests

The link is tested with **`jacktest`**: NESOS's `linktest` (src/linktest.s,
v1.9 and later) brought over to Ninten-dos 32 and renamed, since it now tests
both jacks, not only the video link. It works as `linktest` does (each tone:
the frequency measured, skew, jitter, ok / poor / bad; B stops it), and gains
a second direction:

| Command | What plays the tones | What measures them |
|---|---|---|
| `jacktest` | XS-1 (or a phone, as before) into LOAD | the console, as `linktest` did |
| `jacktest out` | the console, on OUT0 out of SAVE | XS-1, which plays its results back as a reply packet, or sends them on USB serial before the reply path works |

XS-1 starts a sweep when its button is pressed, or when `jacktest` asks for
one.

1. **Loopback on the bench.** GP3 through the output stage into the input
   stage: the Pico reads back its own packets.
2. **`jacktest` with XS-1 as the source.** The same sweep as the app's link
   test, but with exact edges, past 16 kHz. Comparing its jitter column with
   the phone's shows how much XS-1's clean edges buy, and so whether Half's
   step of about 34 CPU cycles has room on real hardware.
3. **`jacktest out`.** The console → XS-1 speed limit, through the SAVE
   circuit.
4. **Echo firmware.** XS-1 answers each request with its own bytes, in Turbo
   and then in Half. A test program sends thousands of patterned packets and
   counts losses each way: this is the packet-level check that Half holds.
5. **Card.** `HELLO`, `DIR`, then read a file put on the card from a PC and
   compare its CRC32.
6. **Write.** Write files of 1, 512, 513 and 4,608 bytes, check them on a PC.
7. **Stress.** Pull the card mid-write, reset the console mid-session, leave
   the nesp32 on port 2 the whole time: nothing should hang, and the nesp32
   should ignore what goes out on OUT0.

The emulator tests (`make test`) can get a model of XS-1 that plays packets
into the recorder input, the way `tests/vidin_test.py` does in NESOS.

## 11. Open questions

* **Console → XS-1 speed**, until `jacktest out` measures it.
* **Half on real hardware**, bring-up steps 2 and 4.
* **The name `jacktest`.** Easy to change before it's in a build.
* **Plain `tload` from XS-1.** With the button (or a small screen) XS-1 could
  also play a chosen file in the tape format, for software that only knows
  tape. Left for later.
* **Drive letter.** `D:\` is a placeholder.
* **Board.** Perfboard first, as the tape interface was.
