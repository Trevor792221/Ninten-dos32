# XS-1: external storage on the keyboard port

**Status: draft spec, nothing built yet.** This branch
(`hardware/external-storage`) holds the hardware and protocol design. The
ROM side (a driver and a new drive in the shell) comes after the board has
been tried on a real console.

XS-1 is a small board that plugs into the expansion port, where the Family
BASIC keyboard goes. It has its own microcontroller and a microSD card.
Ninten-dos 32 sends it commands (list, open, read, write, delete) and it
looks the file up on the card and sends the data back. It is its own device:
it doesn't need the nesp32 and doesn't use the nesp32's line.

![Wiring diagram](wiring.svg)

## Contents

1. [What it has to live with](#1-what-it-has-to-live-with)
2. [Hardware](#2-hardware)
3. [The link: how bits move](#3-the-link-how-bits-move)
4. [Frames](#4-frames)
5. [Commands](#5-commands)
6. [The card](#6-the-card)
7. [Ninten-dos 32 side](#7-ninten-dos-32-side)
8. [Firmware outline](#8-firmware-outline)
9. [Bring-up and tests](#9-bring-up-and-tests)
10. [Open questions](#10-open-questions)

## 1. What it has to live with

The keyboard port's lines are already shared, and the design follows from
that:

| Line | Who already uses it | XS-1 |
|---|---|---|
| OUT0 (`$4016` bit 0) | controller 1 latch, keyboard row reset, tape out, **nesp32 serial out** (rests high, `OUT0_MARK`) | never used, only watched |
| OUT1 (`$4016` bit 1) | keyboard column select (only ever raised with OUT2 high) | **data, console → XS-1** |
| OUT2 (`$4016` bit 2) | keyboard matrix enable, tape read enable | **must be low** while XS-1 talks (keyboard and tape off) |
| `$4017` read strobe (/OE2) | controller port 2 (**nesp32 serial in**), keyboard reads | **clock**: one read = one step |
| `$4017` D0 | nesp32 | never used |
| `$4017` D1–D4 | keyboard keys | **data, XS-1 → console** (4 bits per read) |
| `$4016` D1 | tape in | never used |

Every write to `$4016` in Ninten-dos 32 (the pad read, `kbd_probe`, the
keyboard scan, tape, the nesp32 code) keeps OUT1 low whenever OUT2 is low. So
**OUT1 rising while OUT2 is low** never happens by accident, and XS-1 uses it
as its wake-up.

With OUT2 low the keyboard matrix is switched off, so the keyboard isn't
trying to drive D1–D4 when XS-1 does. To be safe anyway, the keyboard's D1–D4
go through a 2-to-1 switch (U3) on the XS-1 board, and only one side drives
the console at a time.

## 2. Hardware

### Parts

| Ref | Part | Why |
|---|---|---|
| U1 | Raspberry Pi Pico (RP2040) | PIO state machines answer the read strobe in nanoseconds, no interrupt timing to worry about; cheap; USB for flashing |
| U2 | 74LVC125 (or 74LVC245), powered at 3.3 V | brings OUT0, OUT1, OUT2, /OE2 from 5 V down to 3.3 V (LVC inputs are 5 V-tolerant) |
| U3 | 74HCT157, powered at 5 V | picks which side drives `$4017` D1–D4: the keyboard (S = 0) or the Pico (S = 1). HCT inputs read the Pico's 3.3 V as a 1, and its outputs are full 5 V |
| J1 | connector to the console | Famicom 15-pin layout; on an NES, wire it to the 48-pin edge (table below) or plug in through the adapter the tape interface already uses |
| J2 | pass-through connector | same layout as J1, for the Family BASIC keyboard / data recorder adapter |
| J3 | microSD socket or module (SPI, 3.3 V) | the storage |
| D1 | 1N5817 Schottky | console +5 V into the Pico's VSYS, so USB and the console can both power it |
| R1–R4 | 10 kΩ to +5 V | hold the keyboard side of U3 at "nothing pressed" when no keyboard is plugged into J2 |
| C | 0.1 µF at each chip and J3, 10 µF on +5 V | decoupling |

The microSD module should be a bare 3.3 V one (or have its 5 V regulator
bypassed), since it runs from the Pico's 3V3 pin.

### Pins

| Signal | Famicom DA-15 | NES 48-pin | Pico |
|---|---|---|---|
| +5V | 15 | 1, 48 | VSYS through D1 |
| GND | 1 | 2, 47 | GND |
| OUT0 | 12 | 43 | GP7 (through U2, watch only) |
| OUT1 | 11 | 44 | GP4 (through U2) |
| OUT2 | 10 | 45 | GP5 (through U2) |
| /OE2 (`$4017` read) | 9 | 11 (and 17) | GP6 (through U2) |
| `$4017` /D1 | 7 | 20 | U3 1Y ← 1B ← GP0 |
| `$4017` /D2 | 6 | 15 | U3 2Y ← 2B ← GP1 |
| `$4017` /D3 | 5 | 16 | U3 3Y ← 3B ← GP2 |
| `$4017` /D4 | 4 | 18 | U3 4Y ← 4B ← GP3 |
| U3 select S | | | GP8 |
| SD MISO / CS / SCK / MOSI | | | GP16 / GP17 / GP18 / GP19 |
| status LED | | | GP25 (on the Pico) |

Pin numbers are from the nesdev wiki's "Expansion port" page. Every other
J1 pin goes straight to the same J2 pin. On an NES the wiki marks pins 16
and 18 (/D3, /D4) as conditional, so check with a meter that they reach the
board. The tape interface's keyboard wiring already uses them, so they
probably do.

The joypad data lines are inverted on their way to the CPU. **A line pulled
low reads as 1.** XS-1 puts out the nibble inverted so the CPU reads it as
sent. Nothing attached reads as 0.

## 3. The link: how bits move

Every exchange is a run of `$4017` reads, and each read does two things:

* **XS-1 → console:** the CPU reads 4 bits on D1–D4 (`$4017` bits 1–4).
* **console → XS-1:** XS-1 samples OUT1 on the read strobe's falling edge,
  which gives it one bit. The console sets OUT1 with a `$4016` write before
  the read.

After the strobe rises again, XS-1 puts the next nibble on the lines. The
console decides the pace: there is no timing to keep, only the order of
reads. The only rule is to leave at least 2 CPU cycles between a `$4016`
write and the `$4017` read after it (the OUT lines are updated every APU
cycle).

```mermaid
sequenceDiagram
    participant C as Console (6502)
    participant X as XS-1 (Pico)
    Note over C: lock: NMI skips the nesp32,<br/>keyboard scan and probe
    C->>X: $4016 = %011 (OUT1 up, OUT2 low): wake
    Note over X: switch U3 to the Pico, arm the PIO
    C->>X: $4016 = %001, wait 20 µs
    loop request: 8 reads per byte
        C->>X: $4016 = OUT1 bit (OUT0 high, OUT2 low)
        C->>X: LDA $4017 (strobe: XS-1 samples OUT1)
    end
    loop while busy
        C->>X: LDA $4017
        X-->>C: nibble 0 (busy)
    end
    X-->>C: nibbles A, 5 (ready)
    loop reply: 2 reads per byte, high nibble first
        C->>X: LDA $4017
        X-->>C: nibble
    end
    Note over X: whole reply read: U3 back to the keyboard
    Note over C: unlock
```

### Session rules

1. **Lock.** The console sets `xs_busy`. While it is set, the NMI skips
   `net_poll` (the nesp32), the keyboard scan and `kbd_probe`, since they all
   write `$4016` or read `$4017`. The controller-1 read stays as it is: it
   only touches OUT0 and `$4016`.
2. **Wake.** With OUT2 low and OUT0 high, write `$03` (OUT1 up), wait at least
   20 µs, write `$01` (OUT1 down), wait at least 20 µs. On the rising edge
   XS-1 switches U3 to itself and starts counting strobes.
3. **Request.** Bytes go most significant bit first, 8 reads each. The
   nibbles read back during the request mean nothing and are thrown away.
4. **Busy / ready.** After the request XS-1 shows nibble `0` (busy) while it
   works. When the reply is ready it shows `A`, then `5`. The console reads a
   nibble at a time until it sees `A`; the next one must be `5`. Busy and
   "nothing there" look the same, so the console gives up after a time limit
   (section 4).
5. **Reply.** Bytes go high nibble first, 2 reads each.
6. **End.** When the last reply byte has been read, XS-1 switches U3 back to
   the keyboard and waits for the next wake. The console leaves `$4016` at
   `OUT0_MARK` and clears `xs_busy`.
7. **Watchdog.** If XS-1 sees no strobe for 5 ms in the middle of a session,
   it drops the session and switches U3 back. A console reset in the middle
   of a session is cleaned up this way.

### Driver core (6502)

```asm
; Send A, MSB first: 8 reads.  OUT0 stays at mark, OUT2 low.
xs_send:
        sta xs_tmp
        ldx #8
@bit:   asl xs_tmp              ; next bit into C
        lda #0
        rol a                   ; A = bit
        asl a                   ; to bit 1 (OUT1)
        ora #OUT0_MARK
        sta JOY1                ; OUT1 = bit
        nop                     ; OUT lines change every 2 cycles
        lda JOY2                ; strobe: XS-1 takes the bit
        dex
        bne @bit
        rts

; Read a byte into A: 2 reads, high nibble first.
xs_recv:
        lda JOY2
        and #$1E                ; bits 1-4
        asl a
        asl a
        asl a                   ; to bits 4-7
        sta xs_tmp
        lda JOY2
        and #$1E
        lsr a                   ; to bits 0-3
        ora xs_tmp
        rts
```

Rough speed from cycle counts: about 28 cycles a bit out (around 8 KB/s)
and about 40 cycles a byte in (around 40 KB/s), before checksums and loop
overhead. Even at a quarter of that, it's far faster than tape.

## 4. Frames

### Request (console → XS-1)

| Byte | Contents |
|---|---|
| 0 | `$A5` sync. XS-1 drops the session if this is wrong |
| 1 | command (section 5) |
| 2 | sequence number: the console adds 1 per request; XS-1 echoes it |
| 3 | length *n* of the arguments, 0–255 |
| 4 … 3+*n* | arguments |
| last 2 | check: lo = sum of bytes 1 … 3+*n*, hi = sum of the running lo values (the same Fletcher sum as the tape blocks) |

### Reply (XS-1 → console), after the `A` `5` ready nibbles

| Byte | Contents |
|---|---|
| 0 | status (below) |
| 1 | sequence number, echoed |
| 2, 3 | length *m* of the data, lo then hi, 0–256 |
| 4 … 3+*m* | data |
| last 2 | check, as above, over bytes 0 … 3+*m* |

If the check fails either way, the console sends the same request again with
the same sequence number. XS-1 keeps its last reply, so a repeated `WRITE` is
not done twice; it just sends the stored reply again.

### Status codes

| Code | Name | Meaning |
|---|---|---|
| `$00` | OK | |
| `$01` | NOCARD | no card, or the card can't be read |
| `$02` | NOTFOUND | no such file |
| `$03` | EXISTS | `CREATE` or `RENAME` onto a name in use |
| `$04` | FULL | card full, or the directory is |
| `$05` | BADHANDLE | handle not open |
| `$06` | BADCHECK | request check failed: send again |
| `$07` | BADCMD | unknown command or bad arguments |
| `$08` | IOERR | card error while reading or writing |
| `$09` | READONLY | card's lock switch on, or file read-only |
| `$0A` | BADNAME | name doesn't fit 8.3 |

### Time limits (console side)

| Wait | Limit |
|---|---|
| ready after a request | 250 ms (about 15 frames), then the console gives up: *not found* if it never answered `HELLO`, otherwise *timed out* |
| retries on BADCHECK or a bad reply check | 3 |

## 5. Commands

Names are 8.3, upper case, the same as on the disk (`NAME.NXE`). Offsets
and sizes are little-endian, 3 bytes (files up to 16 MB). A handle is one
byte; XS-1 keeps up to 4 open at once.

| Code | Command | Arguments | Reply data |
|---|---|---|---|
| `$01` | HELLO | protocol version (1) | version, firmware version (2), flags (bit 0 card in, bit 1 write-locked), free KB (3), max handles |
| `$02` | DIR | first entry index (2) | up to 16 entries: name (11, space padded, no dot), size (3), attributes (1); empty if past the end |
| `$03` | STAT | name (11) | size (3), attributes (1), date (2, FAT format) |
| `$04` | OPEN | mode (0 read, 1 read/write), name (11) | handle (1), size (3) |
| `$05` | READ | handle, offset (3), count (1, 0 = 256) | the bytes, which can be fewer at the end of the file |
| `$06` | WRITE | handle, offset (3), data (1–248 bytes) | new size (3) |
| `$07` | CLOSE | handle | none |
| `$08` | CREATE | size (3), name (11) | handle (1). The file is made at that size, zero-filled |
| `$09` | DELETE | name (11) | none |
| `$0A` | RENAME | old name (11), new name (11) | none |
| `$0B` | SETDATE | date (2), time (2), FAT format | none. Ninten-dos 32 sends its clock after `HELLO` so new files get the right date |

`WRITE` takes at most 248 bytes because the request's length byte also
counts the handle and offset. Sending is the slow direction anyway, so the
console writes in pieces.

Formatting and folders are left out on purpose: the card is set up on a PC.

## 6. The card

* FAT32 (or FAT16), formatted on a PC.
* XS-1 sees only the folder **`/ND32/`** on the card and makes it if it isn't
  there. Anything else on the card is left alone.
* Long names and names that don't fit 8.3 aren't listed.
* So a program can go on the card from a PC: copy `GAME.NXE` into `/ND32/`.
* Writes go straight to the card, and a file is closed on `CLOSE`, on the
  watchdog and when the card is pulled. Even so, wait for the LED to go out
  before switching off after a write.

## 7. Ninten-dos 32 side

A sketch for the ROM work that comes later, not part of this branch's
changes:

* **A new drive, `D:\`.** `dir D:\` lists the card through `DIR`; `cp`
  copies between `C:\` and `D:\`; `run D:\NAME` loads an NXE program from the
  card straight into a program slot. Wherever `C:\` is the only drive that
  can be written today, `D:\` would be too.
* **`xs`** shows what `HELLO` says (found or not, card in, free space), as
  `ver` does for the nesp32.
* **Lock rules** go in `ext.s` next to the existing line rules: while
  `xs_busy` is set the NMI skips `net_poll`, the keyboard scan and
  `kbd_probe`. A long card write delays the nesp32's clock exchange by a
  frame or two, and the clock's resync every minute covers that.
* **Probe:** `HELLO` once at boot and whenever `D:\` is used while it isn't
  there. No polling every frame.
* The driver goes in a bank with room left. Its core (section 3) is under
  100 bytes. With the frame code and the `D:\` commands, plan on 1–1.5 KB.
* The README and `RELEASE_NOTES.md` get a section once it's in a beta build.

## 8. Firmware outline

Pico C SDK (or Arduino-Pico), FatFs for the card.

* **PIO program 1 (link):** waits for /OE2 to fall, samples OUT1 into the RX
  FIFO, waits for it to rise, then pulls the next nibble from the TX FIFO onto
  GP0–3 (inverted). If the TX FIFO is empty it outputs the busy nibble `0`.
  DMA keeps the TX FIFO fed during a reply.
* **Core 0:** watches for the wake edge (GPIO interrupt on GP4 rising while
  GP5 is low), sets GP8, collects the request bits from the RX FIFO, checks
  the frame, runs the command, queues the reply nibbles with `A` `5` in
  front, then clears GP8 once all of them have been read.
* **Core 1:** card work, so a slow card write never holds up the link.
* **Watchdog:** a 5 ms timer, restarted on every strobe, ends a stuck session.
* **LED:** on while a file is open for writing or a card write is pending.

## 9. Bring-up and tests

1. **Power only.** J1 in, no card: the Pico runs, U3 stays on the keyboard
   side, and with a keyboard in J2 it still types (`kbd_probe` finds it).
   With the nesp32 on port 2 the clock still syncs.
2. **Loopback firmware.** The Pico answers every request with the request's
   own bytes. A small test program sends patterns (`$00`, `$FF`, `$55`, `$AA`,
   counting) thousands of times and counts errors.
3. **Card.** `HELLO`, `DIR`, then read a file put on the card from a PC and
   compare its CRC32 with the PC's.
4. **Write.** Write files of 1, 248, 249 and 4,608 bytes (the whole `C:\`
   disk), read them back on a PC.
5. **Stress.** Copy while the nesp32 is syncing the clock and a background
   task is running; pull the card in the middle of a write; reset the console
   in the middle of a session. Nothing should hang, and after a pulled card
   the next `HELLO` should say NOCARD.
6. **Tape.** A tape save and load with XS-1 in line still works.

The emulator tests (`make test`) can get a model of XS-1 that answers at
`$4016`/`$4017`, the same way the nesp32 link is tested.

## 10. Open questions

* **Drive letter.** `D:\` is a placeholder.
* **Folders on the card.** Flat `/ND32/` for now. Ninten-dos 32's folders
  map to the ROM, so card folders could come later as `D:\NAME\`.
* **Board.** Perfboard first (as the tape interface was), then maybe a PCB
  with the Pico's RP2040 on it directly.
* **Famicom vs NES connector.** Which one J1 should be on the first build
  depends on how the tape interface is wired to the NES.
