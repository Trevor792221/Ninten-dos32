# Ninten-dos 32

[![Download beta build 18](https://img.shields.io/badge/Download-Beta%20build%2018%20(.nes)-f0a020?style=for-the-badge&logo=github)](https://github.com/Trevor792221/Ninten-dos32/raw/beta/ninten-dos32-build18.nes)

The button gets the newest beta build from the `beta` branch. What changed
in it is in [`RELEASE_NOTES.md`](RELEASE_NOTES.md).

**Build numbers.** Every beta build has a number, one more than the build
before. It's in the ROM's file name (`ninten-dos32-build18.nes`) and in what
`ver` prints (`NINTEN-DOS 32 beta build 18`). The number is kept in the
`BUILD` file. For a new beta build: add 1 to `BUILD`, run `make test`, then
`make dist`. `make dist` puts the ROM in place of the last one and prints its
CRC32 and SHA-1 for the release notes. Then update the button above, and
commit. Older builds are in the `beta` branch's history.

Ninten-dos 32 is [NESOS](https://github.com/Trevor792221/NESOS) v1.7, a small
preemptive multitasking operating system for the NES / Famicom, made to work
with a [nesp32](https://github.com/Armitage64/nesp32) on controller port 2.
The nesp32 is an ESP32 on Wi-Fi that answers the console over a serial line,
and Ninten-dos 32 uses it to keep its clock right.

**Status: beta.** Builds go on the `beta` branch, with the ROM as
[`ninten-dos32-build18.nes`](ninten-dos32-build18.nes) and what changed in
[`RELEASE_NOTES.md`](RELEASE_NOTES.md). Nothing is released as stable until
it has been tried on a real console.

## What's new over NESOS v1.7

* **A Bluetooth keyboard.** A keyboard paired with the nesp32 types at the
  prompt, in BASIC and in the editor, as the Family BASIC keyboard does.
  Pair one with `nesp32`, then `pair a keyboard`. Its arrows, Escape,
  Ctrl+Enter and Ctrl+Escape are the controller's D-pad, B, START and
  SELECT, so they work in menus too (the setup screen, `view`). It needs a
  StickS3 and a Bluetooth LE keyboard. The nesp32 holds keys typed while the
  console is busy until it's ready for them, so none are lost. A nesp32
  firmware with no keyboard service is said hello to again without it, and
  everything else works as before.
* **`D:\`, the SD card in XS-1.** With XS-1 on the Family BASIC
  keyboard's tape jacks, its card (its `/ND32/` folder) is drive `D:\`:

  ```
  dir D:\              the card's files, sizes and free space
  type D:\README       a file as text (cat too)
  cp D:\GAME           from the card to C:\ (as C:\game)
  cp D:\GAME.NXE prog  ...under another name
  cp notes D:\         from C:\ to the card (as NOTES.TXT; a program
                       goes as NAME.NXE), replacing one there
  del D:\OLD.TXT       delete (rm too)
  ren D:\A.TXT B       rename (it keeps .TXT; mv too)
  run D:\SPIN          run a program straight from the card
  ```

  Names on the card are 8.3; with no extension, `D:\NAME` finds `NAME`,
  `NAME.NXE` or `NAME.TXT` (`run` tries `.NXE` first). C:\ names have no
  extension, so `GAME.NXE` comes over as `game`. A copy to C:\ goes into
  blocks of its own and becomes the file only once all of it has come, so
  one that fails leaves C:\ as it was. The console sends the nesp32's
  clock to XS-1, so files get the right date. `run D:\` takes programs of up
  to 512 bytes (one block); a bigger one is `cp`'d to C:\ first. Each
  command is one XSP session, with the NMI (and the status bar's clock) off
  for it; between blocks it pauses to print. The commands work from any
  folder. `help` has a line for it.
* **Speed tests for XS-1 on the tape jacks.** XS-1 is a storage board for
  the Family BASIC keyboard's SAVE and LOAD jacks (its spec, wiring and
  firmware are on the `hardware/external-storage` branch). `jacktest` times
  tones played into LOAD (NESOS's `linktest`, renamed), and `jacktest out`
  plays them on SAVE for XS-1 to time. `xs` says hello to XS-1; `xs speed`,
  `xs echo` and `xs stream` move 512-byte blocks and print bytes a second;
  `xs stats` shows what XS-1 lost; `xs profile` and `xs up` set the timing.
  `help xs` and `help jacktest` list the options.
* **`tload` works on a real keyboard.** Checking B no longer switches the
  recorder input off (NESOS v1.10's fix).
* **`nesp32`: set up the nesp32 from the console.** No other ROM is needed
  to put the nesp32 on Wi-Fi or to pair a Bluetooth keyboard with it. The
  `nesp32` command opens a setup screen that shows the Wi-Fi state (the
  network, its address and signal) and the keyboard's. From it you can:
  * **join a network** from a scan (`*` marks one with a password), or
    **by its name** for a hidden one. The password is typed on the
    on-screen keyboard, in pieces if it's longer than a line: an empty line
    ends it. It goes to the nesp32 and is wiped from the console's RAM
    straight after.
  * **pair a keyboard:** put it in pairing mode, choose it from the list.
  * **forget** the network or the keyboard.

  The nesp32 keeps both over power-off. Up and down choose, A does it, B
  leaves.
* **Programs load from the disk.** Programs are now files on the disk in NXE
  format (Ninten-dos eXecutable), not code built into the ROM. Type a
  program's name, or `run NAME`, to start it. `run` on its own lists the
  programs on the disk, and `dir` shows them as `NAME.NXE`.
  * Background programs are tasks, as before: up to three at once, each
    loaded into its own 512-byte slot of the cartridge's RAM and relocated
    to fit there.
  * Foreground programs run in the shell's place and can read what you
    type.
  * Programs use the OS only through a fixed system call table at `$FD00`,
    which is the same in every build. So a program built once keeps
    working on later builds. See [`sdk/README.md`](sdk/README.md) to write
    one.
* **The demos and `guess` are programs now.** Each has its own branch,
  [`program/spin`](../../tree/program/spin),
  [`program/count`](../../tree/program/count),
  [`program/tune`](../../tree/program/tune),
  [`program/ball`](../../tree/program/ball) and
  [`program/guess`](../../tree/program/guess), with its source and the built
  `.nxe`. BASIC stays built in. A program needs at most 496 bytes, and BASIC
  is 3 KB.
* **Getting a program onto the console:**
  * **nesp32:** `install NAME` downloads `NAME.nxe` from the program's
    branch over Wi-Fi and saves it to the disk. `install NAME URL` downloads
    from any address. GitHub only serves these files while the repository
    is public, because the nesp32 can't sign in.
  * **Tape:** `tools/tapewav.py` makes a WAV of the file, in the form
    `tsave` writes. Record it to a cassette and load it with `tload NAME`.
* **The disk is 4.5 KB now (was 6 KB).** Its last 12 blocks (1.5 KB) became
  the three program slots. A v1.7 disk that doesn't use those blocks is kept
  as it is. One that does is formatted once, at the first boot.

* **The clock sets itself.** With a nesp32 on controller port 2 that is on
  Wi-Fi, the clock is set from the nesp32's network time a moment after
  power-on and again every minute. (A NES's clock runs a few seconds an hour
  fast on its own, so the resync also keeps it accurate.) If there is no
  nesp32, the clock works as before: set it in the BIOS or with `time`.
* **Time zone and summer time in the BIOS.** The time zone goes from UTC-12:00
  to UTC+14:00 in 15-minute steps. Summer time can be `off`, `on` (always one
  hour ahead), `US rule` (second Sunday of March to first Sunday of November)
  or `EU rule` (last Sunday of March to last Sunday of October, at 01:00 UTC).
  Both are kept in battery-backed RAM, and the clock follows a change at once.
  Southern-hemisphere rules aren't built in: use `on` and `off` by season.
* **`date`** prints the day, the date, the time, the zone and what the nesp32
  link is doing. The date is known only once a nesp32 has set the clock.
* **Folders, as in cmd.** The prompt shows where you are (`C:\>`,
  `C:\SYSTEM>`). `cd` moves between folders (`cd system`, `cd ..`, `cd \`,
  `cd\bin`, `cd C:\APPS`), `dir` lists one (`dir /w`: wide) and `tree` shows
  them (`tree /f`: with their files).

  ```
  C:\            the folders, and your own files (the battery-RAM disk)
  C:\SYSTEM      the parts of the OS: KERNEL.SYS, NESP32.SYS, FONT.CHR...
  C:\BIN         the shell's commands, one .COM each
  C:\APPS        BASIC.EXE
  C:\DIAG        NESDIAG.NES
  C:\ROM         BANK0.BIN to BANK7.BIN: the whole ROM, 16 KB a bank
  ```

  **The files are the ROM's real address ranges**, not stand-ins. Each file
  in `C:\SYSTEM`, `C:\APPS` and `C:\DIAG` is the bytes that part of the OS
  takes in the ROM: one or more ranges ("extents") in the banks. The build
  works them out from the assembler's debug information
  (`tools/gen_romfiles.py`; the build runs twice to put them in). `dir`
  shows where each file starts (`KERNEL   SYS 7:C577   2525`: bank 7,
  address $C577, 2,525 bytes). `type` says what a file is and lists every
  range it takes (`7:C577-CCCA 7:E735-E8DD ...`). A command in `C:\BIN`
  shows where its code starts, and `type ls.com` gives its help. In
  `C:\DIAG` `nesdiag` starts NES-Diag.

  Commands that read or write your files (`new`, `edit`, `rm`, `cp`,
  `echo ... > FILE` and so on) work in `C:\` only. Elsewhere they say
  `access denied`. The other commands work anywhere.
* **`view`: hex and 6502 assembly.** `view FILE` opens any file of the ROM's
  folders, and `view 7:C000`, `view $C000` or `view $0300` open an address:
  any ROM bank, RAM ($0000-$07FF) or the cartridge's RAM ($6000-$7FFF).
  Every line shows the real bank and address. A switches between hex and a
  6502 disassembly (the 151 documented opcodes; other bytes show as `???`).
  Up and down move a line, left and right move a page, and B leaves the
  viewer. A file made of several ranges is shown range after range, so the
  addresses jump where it does.
* **The system tasks can't be killed.** `kill` takes tasks 3-5 only; for
  0 (idle), 1 (shell) and 2 (the status-bar clock) it says so and does
  nothing.
* **`ver`** and the BIOS show the link's state: `not found`, `asking...`,
  `no time yet` (the nesp32 is there but isn't on a network yet, or hasn't
  reached a time server), `update it` (its firmware doesn't speak this
  protocol) or `time synced`.

### Using it with a nesp32

1. Put the nesp32's current firmware on it, as its own guide says. To join
   it to your Wi-Fi, type `nesp32` at the prompt and choose `join a
   network` (or use nesp32's own Setup ROM). The clock needs only the
   firmware's built-in `SYS` service; `install` uses `HTTP`, and the setup
   screen `NET` and `KBD`, all in the stock firmware.
2. Plug its hat into **controller port 2**, switch the nesp32 on, and power on
   the console. The nesp32's screen shows `ND32` once Ninten-dos 32 has said
   hello.
3. Hold SELECT + START at power-on for the BIOS, and set `time zone` and
   `summer time`. For example Central time in the US is `UTC-6:00` with
   `US rule`; Germany is `UTC+1:00` with `EU rule`.

There is no second local controller with a nesp32 on port 2; Ninten-dos
never used one. The Famicom expansion-port controller and the Family BASIC
keyboard still work.

### What it's written in

The whole ROM is 6502 assembly language, assembled with ca65 and linked with
ld65 (the cc65 tools). There's no compiler or high-level language. The NES's
CPU, a Ricoh 2A03, is a 6502 core, so what `view` disassembles is the code
exactly as it was written, less the labels and comments. The build tools in
`tools/` are Python, and the tests run the ROM in the cynes emulator and on
py65.

### How it fits around NESOS

* **v1.7's code is where v1.7 had it.** NESOS v1.8 moved v1.7's code by a
  few bytes and stopped booting on a real console, though every emulator
  booted it. So Ninten-dos 32 changes v1.7's code only with same-size patches
  (a `jsr` in place of a `jsr`, and so on) and puts its own code after it.
  Banks 0-3 and the reset stubs are v1.7's byte for byte.
  `tools/check_v17.py` lists every patched byte (22 runs, each marked
  `v1.7:` in the source), and `make test` runs it.
* **Bank 5 holds data, read through a bank switch.** Banks 6 and 7 are
  nearly full: about 230 bytes are free in bank 6 and about 410 in bank 7.
  So the folders' descriptions, help text, the address tables and the
  disassembler's tables are in bank 5, which was empty in v1.7. `far.s`
  reads them, and any other bank the viewer shows. It switches the bank in,
  copies up to 32 bytes and switches bank 6 back. The NMI reads bank 6's
  tables, so NMIs are off for that moment, a few hundred cycles at most. An
  NMI due meanwhile comes as soon as they're on again, still inside the
  vblank. Code can't go in bank 5 this way, only data. Bank 3 is still
  empty.
* **Bank 4 holds code that runs in its task's own bank.** Each task now has
  a bank at `$8000`, kept in `task_bank` and put back by the task switch
  (`banks.s`, a same-size patch in v1.7's `task_switch`). `call_far` maps a
  bank in for the task that calls it, runs a routine there and maps the
  task's own bank back. Every other task, and the NMI, still see bank 6's
  tables, because bank 4 starts with a copy of bank 6's font and data
  (`tools/dupbank.py`, after the link). So code in bank 4 can call bank 7's
  routines, which read those tables, but none of bank 6's code. MMC1's
  register is written a bit at a time, so each switch starts by resetting
  it, and the bank is noted before it's written: a write that a task
  switch cuts short is written again whole. The `nesp32` setup screen and
  `view`'s viewer are there, about 4 KB, and `tools/check_ovl.py` (run by
  `make test`) checks that none of it uses bank 6's own code or data.
  The Bluetooth keyboard's NMI code is at the end of bank 6 (`NMI6`,
  `$BD00`), and bank 4 has a copy of it there too.
* **Exchanges happen inside the NMI.** NESOS switches tasks in its NMI, so
  the link can't be used from a task (an NMI in the middle of a byte would
  ruin it). At most one exchange is made per frame, after the NMI's other
  work, with a receiver that has its own timeout (4.15 ms x 2). Usually
  there's one exchange a minute. A task that needs one (the `nesp32` setup)
  leaves its request in a mailbox (`mailbox.s`), and the NMI makes the
  exchange and leaves the reply. A request that gets no reply is sent again
  with the library's `nesp_again`, so the nesp32 never does it twice. An exchange takes about 14,000 CPU cycles,
  and a missing nesp32 about 19,000, leaving room in the 29,780-cycle frame.
  The local time is worked out in the next NMI (up to about 14,500 cycles).
* **OUT0 rests high.** `$4016` bit 0 is the controllers' latch, the Family
  BASIC keyboard's row reset, the Data Recorder's output and the line to the
  nesp32. v1.7 left it low and scanned the keyboard matrix every frame, which
  the nesp32 would hear as a 1,400-cycle break each frame. Now:
  * the controller is read by dropping OUT0 for the 8 reads, with no
    separate strobe pulse;
  * the keyboard is looked for 4 times a second without dropping OUT0, and
    it's only scanned once it has answered 3 looks in a row. Then the pad is
    read inside the scan, so OUT0 still falls just once a frame;
  * tape saving and loading leave it high when they finish. (While a tape
    is saving, the nesp32 hears noise; it ignores anything that isn't a
    whole, good frame.)
* **The link library** is nesp32's own `nes/lib/nesp.inc`, copied into
  `src/nesp/` (GPL-3.0). `tools/gen_link.py` writes the cycle-counted send and
  receive routines; it's a smaller rewrite of nesp32's generator for the one
  receiver Ninten-dos uses, with the same timing. The CRC uses a 32-byte table
  and works a nibble at a time, not nesp32's 512-byte table. That saves 480
  bytes of bank 7 and costs about 130 cycles a byte.

### What has been tested

* `tests/nesp_test.py` runs the ROM's link code on py65 against a model of
  the nesp32's line, written from nesp32's protocol document. The model
  checks every bit at 21 cycles a bit, the CRC, the hello and SYS TIME. It
  also checks the retry rules, a slow reply, a nesp32 with no time yet, a
  nesp32 unplugged and plugged back in, and the frame budget. It checks the
  local time against Python's time zone database for 13 zones, 2011-2099,
  including every changeover hour.
* `tests/famikey_test.py` checks that OUT0 rests high and falls once a frame,
  with and without a keyboard, and that the keyboard is found and lost when
  plugged in and out.
* `tests/xs_test.py` runs the XSP driver on py65 against a model of XS-1 on
  the tape jacks: requests and replies both ways, every half the console
  sends checked to the cycle, every phase of the reader's polling loop, a
  lost reply, no XS-1. `tests/xs_shell_test.py` checks `jacktest` and `xs` at
  the prompt.
* `tests/drive_d_test.py` runs the `D:\` commands on py65 against that model
  with a card added (the spec's file commands, checked against XS-1's
  firmware): listings of more than one reply, copies both ways with exact
  contents, a lost reply mid-copy, a full C:\ left as it was, replacing on
  both drives, rename, delete, `run`, no card, no XS-1, and the date sent.
* NESOS's own tests all pass (shell, BASIC, tape, BIOS, boot from all MMC1
  power-on states, NES-Diag, vblank budget).
* **Not yet done on hardware:** XS-1, a real nesp32, a real console, the Family
  BASIC keyboard's probe through real wiring, and real reply times (the
  receiver waits up to 8.3 ms).

## Licence

Ninten-dos 32 includes nesp32's link library (`src/nesp/nesp.inc`) and follows
its link generator, which are under the GNU GPL version 3
(`src/nesp/LICENSE`). A ROM built from this tree includes that code.

---

The rest of this README is NESOS's, from v1.7. On screen the system now says
NINTEN-DOS 32.

# NESOS (v1.7)

A small preemptive multitasking operating system for the Nintendo Entertainment
System / Famicom. It's written in 6502 assembly and built to run on original
hardware.

* **Preemptive multitasking.** Six task slots with round-robin scheduling on
  every vblank. Each task has its own stack slice and its own zero-page context.
  It also has `sleep`/`yield` system calls.
* **Shell.** About 40 commands plus BASIC, including file management (create, edit,
  copy, rename, search), shell scripts with an `autorun` file, task control,
  a memory monitor, a calculator, a clock and a game. `help CMD` explains
  any command.
* **BASIC.** A small integer BASIC with `PRINT`, `IF`, `FOR`, `GOSUB`,
  `INPUT` and controller input through `PAD()`. Programs are saved as
  ordinary files, and `basic FILE` runs one from the shell or a script.
* **Famicom Data Recorder.** Save files and BASIC programs to cassette
  with the HVC-008, and load them back (`tsave`, `tload`, `CSAVE`, `CLOAD`).
* **Filesystem.** A FAT-style filesystem kept in the cartridge's
  battery-backed WRAM, so files survive power-off.
* **On-screen keyboard.** Driven entirely by the standard controller.
* **Famicom keyboard.** The Family BASIC keyboard (HVC-007) works for typing,
  and it's detected automatically.
* **Console driver.** A 30×18 scrolling terminal, a status bar with a clock,
  per-task widgets and five colour themes, black and white by default.
* **BIOS setup.** Hold SELECT + START at power-on to see the CPU, clock
  speed, memory and self-test result, set the time and pick a 12- or
  24-hour clock.
* **Hardware diagnostics.** [NES-Diag](https://github.com/Trevor792221/NES-Diag)
  is built into the cartridge. `diag`, or `diagnostics` in the BIOS setup,
  restarts the console into it; RESET comes back to NESOS.
* **Sound.** Key clicks, plus a background music task on the APU.

## Building

You need [cc65](https://cc65.github.io/) (`ca65`/`ld65`) and Python 3.

```sh
make            # -> build/nesos.nes
make test       # needs: pip install cynes py65 numpy pillow
```

## Running on real hardware

The ROM is a standard **MMC1 / SNROM** cartridge image (iNES mapper 1, NES 2.0
header). It has these parts:

| Part     | Size   | Notes |
|----------|--------|-------|
| PRG-ROM  | 128 KB | eight 16 KB banks: NES-Diag in 0-2, NESOS in 6-7; reset stub in every bank but 0 |
| CHR-RAM  | 8 KB   | font is uploaded at boot |
| PRG-RAM  | 8 KB   | battery-backed; holds the filesystem |

* **Flash carts** such as the EverDrive N8 / N8 Pro, PowerPak or similar: copy
  `build/nesos.nes` to the SD card and run it. Battery saves give you
  persistent files.
* **Reproduction / donor board:** use any SNROM board (for example NES-SNROM-0x,
  or a Famicom equivalent). It needs 8 KB CHR-RAM and 8 KB battery-backed
  WRAM.
  * Burn the 128 KB PRG image, which is the `.nes` file minus its 16-byte
    header, to a 27C010 or similar.
  * On a larger EPROM (27C020…), repeat the 128 KB image to fill the chip.
* **NTSC, PAL and Dendy** are all supported. The region is detected at boot
  by timing a frame, and the clock runs at 60 or 50 Hz to match.
* **Famicom expansion-port controllers** work as well as controller 1.
* **Family BASIC keyboard (HVC-007).** Plug it into the Famicom expansion
  port and type. See [Family BASIC keyboard](#family-basic-keyboard) below.

### Hardware-correctness details

* **PPU access only in vblank.**
  * Tasks never touch PPU registers.
  * They write a nametable shadow in WRAM and mark rows dirty.
  * The NMI streams at most 3 rows per frame, or 1 row plus a full palette.
  * The worst-case NMI is about 1775 CPU cycles, against an NTSC vblank of
    about 2273. `tests/nmi_timing.py` checks this budget by counting cycles.
* **Safe boot.**
  * The PPU gets two vblanks to warm up.
  * The APU frame IRQ and DMC IRQ are disabled.
  * OAM DMA runs every frame.
  * The CHR-RAM upload happens with rendering off.
* **Power-on self test.** Every boot checks the hardware before the OS
  starts, and the shell's first line reports the result
  (`self test ok: CPU 2A03 RAM 10K`, internal and cartridge RAM together).
  * **Internal RAM** (2 KB): every byte gets `$55` and `$AA`, then a unique
    value per byte catches address-line faults. This test uses registers
    only, because the RAM it tests can't be trusted yet.
  * **Cartridge WRAM** (8 KB): the same `$55`/`$AA` test, but each byte is
    saved and put back, so the files in battery-backed RAM are kept.
  * **How much RAM there is** (`memsize.s`). Each 2 KB part of
    `$0000-$1FFF` and of `$6000-$7FFF` gets a marker, last part first; a
    part that still holds its own marker is real RAM, not the one below it
    repeated. So an expanded console's internal RAM is found as 4 or 8 KB
    (a stock NES's 2 KB is repeated four times), and the RAM past `$07FF`
    then gets the same `$55`/`$AA` and own-value tests. Cartridge RAM must
    be all 8 KB, or the console stops with `cartridge WRAM error at $6800`;
    its markers are put back, so the disk is kept. The boot screen, the BIOS
    and the shell's first line show what was found (`RAM 16K` with 8 KB
    inside). Ninten-dos 32 itself uses only the first 2 KB of internal RAM.
  * **CPU**: nine groups of instruction tests (loads, ADC, SBC, shifts,
    logic and BIT, compares, increment/decrement, addressing modes, stack and
    subroutines) compare results and N/V/Z/C flags with known values. It
    also tells a Ricoh 2A03 (no decimal mode) from a stock 6502; `ver` shows
    which was found.
  * On a failure, NESOS writes an error screen straight to the PPU, naming
    the bad RAM page (e.g. `internal RAM error at $0300`) or the failed CPU
    test, and halts.
  * `tests/post_test.py` injects stuck bits, a dead address line, missing
    WRAM and a broken ADC, and checks each one is caught.
* **Robust MMC1 reset.**
  * The reset stub and vectors are mirrored at the end of every PRG bank
    except bank 0, so the cart boots whatever state the MMC1 powers up in.
    Bank 0 holds NES-Diag's code and can't have one; it only shows at
    `$C000` if the MMC1 powers up in PRG mode 2 with bank 0 selected.
  * The stub turns off NMI first, because a Famicom's reset button doesn't
    reset the PPU.
  * `tests/mmc1_boot.py` boots the ROM from all 256 mapper power-on states,
    apart from the 8 that put bank 0 at `$C000`.
* **Stray interrupts are handled.** The IRQ handler acknowledges stray APU and
  DMC interrupts. BRK, the yield system call, is told apart by the B flag.
* **Mapper writes are safe.** Only plain `sta` instructions write to the MMC1,
  never read-modify-write instructions.
* **Filesystem integrity.**
  * The filesystem is checked at mount: magic bytes plus FAT sanity. A
    corrupt disk is reformatted.
  * A directory entry's first byte is written last, so a power loss during a
    save never leaves a half-written file.

## Using it

### Boot screen

On screen the system is called NINTEN-DOS. At power-on it shows each boot
stage as it goes, with a progress bar at the bottom of the screen:

```
NINTEN-DOS 32 starting up.

cpu ........ 2A03 ok
ram ........ 2K ok
wram ....... 8K ok
video ...... NTSC 60Hz
keyboard ... pad only
disk ....... 6016 bytes free
clock ...... started
shell ...... ready

 mounting the disk
[################--------]  66%
```

* The CPU and RAM checks are the power-on self test. It runs before the
  screen comes on, so the boot screen reports what it found.
* The disk is mounted and the status-bar clock is started at their own
  steps.
* Each step is held for a moment so it can be read, and the whole boot takes
  about 4.5 seconds. Then the screen clears and the shell starts.

| Button  | Action                           |
|---------|----------------------------------|
| D-pad   | move on the on-screen keyboard (auto-repeat) |
| A       | type the selected key            |
| B       | backspace (auto-repeat)          |
| START   | enter                            |
| SELECT  | toggle shift (uppercase/symbols) |

### BIOS setup

Hold **SELECT + START** while the console powers on or resets, until the
BIOS screen appears:

```
NINTEN-DOS 32 BIOS SETUP

cpu           Ricoh 2A03
clock         1.79 MHz  NTSC
ram           2048 bytes ok
cart ram      8192 bytes ok
self test     passed
disk free     4480 bytes
nesp32        time synced
> hour        13
  minute      58
  clock       24-hour
  time zone   UTC-6:00
  summer time US rule
  diagnostics
  exit

time now      13:58:00
```

* Up and down choose an item. Left and right change the hour, the minute, the
  clock format, the time zone (15 minutes a press) or the summer time rule.
  START, or A on `exit`, carries on with the boot.
* With a nesp32 that knows the time, an hour or minute set here is set again
  from the nesp32 within a minute.
* A on `diagnostics` restarts into NES-Diag, the same as the `diag` command
  (see [Hardware diagnostics](#hardware-diagnostics)).
* **Clock speed** is the CPU clock for the region found at boot: 1.79 MHz
  (NTSC), 1.66 MHz (PAL) or 1.77 MHz (Dendy).
* **RAM** shows the console's 2 KB and the cartridge's 8 KB with the result
  of the power-on self test. If that test fails, the console stops at an
  error screen before it gets this far.
* **12- or 24-hour clock.** The choice is kept in battery-backed memory, so
  it survives power-off and `format`. The status bar and the `time` command
  use it. The time itself starts at midnight at every power-on, as the
  cartridge has no real-time clock.

### Hardware diagnostics

The cartridge also carries [NES-Diag](https://github.com/Trevor792221/NES-Diag),
a diagnostic ROM that tests the CPU, work RAM, PPU, APU and controller ports.
Type `diag`, or pick `diagnostics` in the BIOS setup, to restart into it.
It runs its power-on tests and shows the results; START opens its menu of
interactive tests (controllers, colours, sprites, scrolling, sound). See
NES-Diag's README for what each test does and its beep codes.

* Press **RESET** to come back to NESOS. Files are kept: NES-Diag never
  writes to the cartridge's WRAM, which is also switched off while it runs
  (on MMC1B chips).
* `diag` works like inserting the NES-Diag cartridge: its CHR is copied into
  CHR-RAM, and the MMC1 is switched to 32 KB mode with NES-Diag's two banks
  mapped. Its tests see the same hardware they would on its own NROM board,
  including the CHR checksum and vertical mirroring.
* To update it, replace `diag/nesdiag.nes` with a new NES-Diag build and run
  `make`. `tools/mkdiag.py` checks that the image fits.

### Family BASIC keyboard

Plug the Family BASIC keyboard (HVC-007) into the Famicom's expansion port and
type normally; NESOS detects it automatically. The controller and the
on-screen keyboard keep working alongside it, and `ver` shows whether the
keyboard was detected.

| Key            | Action |
|----------------|--------|
| letters        | lowercase; hold SHIFT for uppercase |
| SHIFT + number row | `! " # $ % & ' ( )` (the keycap legends) |
| SHIFT + symbol | `[`→`{`  `]`→`}`  `;`→`+`  `:`→`*`  `@`→`` ` ``  `-`→`=`  `^`→`~`  `,`→`<`  `.`→`>`  `/`→`?`  `¥`→`\|` |
| `¥`            | `\` |
| RETURN         | enter |
| DEL            | backspace |
| SPACE          | space |

Held keys auto-repeat. The keys F1–F8, KANA, GRPH, CTR, ESC, STOP, INS,
CLR HOME and the arrow keys don't do anything yet.

How the driver works:

* **When it runs.** The matrix (9 rows × 2 columns × 4 keys) is scanned
  every frame by the NMI. The scan happens after the vblank-critical PPU
  work and takes about 2,700 cycles.
* **Timing.** The driver follows the documented settle times: about 12
  cycles after the reset write, and at least 50 cycles between selecting a
  column and reading it.
* **Presence check.** Each scan also checks that the keyless 10th row reads
  all-released and that the disabled matrix reads zero. Scans showing 7 or
  more keys held at once are rejected. Together these keep it quiet on an
  NES, with a Zapper plugged in, or with nothing attached.
* **Tests.** `tests/famikey_test.py` runs the driver against a model of the
  keyboard's protocol, ported from the Mesen emulator.

### Working with files

```
> new notes            create an empty file
> edit notes           type lines; each one is added to the file
* buy milk
* call bob
* .                    a lone "." saves (.q quits, .l lists, .d deletes last line)
> cat notes            show it
> echo hi > greeting   or write a one-line file directly (>> appends)
```

Files are kept in the cartridge's battery-backed RAM: up to 16 files, 6 KB in
total, and 1 KB per file.

### Commands

Type `help` for the list, or `help CMD` for how to use one command.

```
Files
  ls | dir             list files with sizes and free space
  new FILE             create an empty file          (alias: touch)
  edit FILE            open/create FILE; typed lines are appended
                         .  save   .q quit   .l list   .d delete last line
  cat FILE             show a file                   (alias: type)
  echo TEXT            print text
  echo TEXT > FILE     create/overwrite a file
  echo TEXT >> FILE    append a line to a file
  cp FROM TO           copy a file                   (alias: copy)
  mv OLD NEW           rename a file                 (alias: ren)
  rm FILE              delete a file                 (alias: del)
  wc FILE              count lines, words and bytes
  grep WORD FILE       show the lines that contain WORD
  df                   free disk blocks
  format yes           erase the disk

Tasks and scripts
  ps                   list tasks and their state
  run [NAME] | NAME    start a program from the disk (run alone: list them)
  install NAME [URL]   download a program with the nesp32 and save it
  kill N               stop task N (2-5)
  sh FILE              run each line of FILE as a command
  wait N               pause N seconds (useful in scripts)

Numbers
  calc A op B          16-bit arithmetic: + - * / %
  hex N                decimal to hex
  dec N                hex to decimal
  rand [N]             random number 0..N-1 (default 100)

System
  time [HH:MM]         show/set the clock, set in 24-hour time (there is no RTC,
                         so set it after power-on, here or in the BIOS setup)
  up | uptime          time since boot
  mem ADDR             hex dump 64 bytes (I/O registers are skipped)
  poke ADDR VAL        write a byte (RAM and WRAM only)
  theme 0-4            black and white (default), green, white/blue, amber, ocean
  snd                  toggle sound
  ver                  system information
  cls                  clear the terminal
  reboot               warm restart (files are kept)
  diag                 restart into the NES-Diag hardware test (RESET returns)
  date                 the date, time, zone and the nesp32 link's state
  nesp32               set up the nesp32: Wi-Fi and a Bluetooth keyboard
  !                    repeat the previous command

Folders
  cd [PATH]            change folder: cd system, cd .., cd \, cd\bin
  tree [/f]            show the folders (/f: and their files)
  view FILE | ADDRESS  the ROM as hex or 6502: view kernel.sys, view 7:C000

BASIC
  basic                start the BASIC prompt ( ] )
  basic FILE           run a BASIC program, then return to the shell

Data Recorder
  tsave FILE           save a file to cassette
  tload [FILE]         load FILE (or the next file) from cassette onto the disk
```

### BASIC

`basic` starts a small integer BASIC. Type a line with a number to add it
to the program, type just the number to delete that line, and type anything
else to run it straight away. `bye` returns to the shell.

```
] 10 input "how many";n
] 20 for i=1 to n
] 30 ? i;" x 7 = ";i*7
] 40 next
] save times
saved 67 bytes
] run
how many? 3
1 x 7 = 7
2 x 7 = 14
3 x 7 = 21
```

| | |
|---|---|
| Statements | `PRINT` (or `?`), `LET`, `IF expr THEN line/statement`, `GOTO`, `GOSUB`, `RETURN`, `FOR v = a TO b [STEP c]`, `NEXT [v]`, `END`, `STOP`, `REM` (or `'`), `INPUT ["prompt";] v`, `CLS`, `POKE addr,value`, `WAIT frames` |
| Commands | `RUN`, `LIST`, `NEW`, `SAVE name`, `LOAD name`, `CSAVE name`, `CLOAD [name]`, `BYE` |
| Functions | `RND(n)` 0..n-1, `ABS(n)`, `PEEK(addr)`, `PAD(0)` controller 1 buttons (A=128 B=64 SELECT=32 START=16 up=8 down=4 left=2 right=1) |
| Operators | `+ - * / %`, comparisons `= <> < <= > >=` (1 for true, 0 for false), parentheses |

* Numbers are signed 16-bit integers, and the variables are the letters A-Z.
* Several statements can go on one line, separated by `:`. In `PRINT`, `;`
  joins items and `,` moves to the next 8-column tab stop. A `;` at the end
  of a line leaves the cursor there.
* Keywords and variables work in upper or lower case.
* Press **SELECT** to stop a running program. B is left for games that read
  `PAD(0)`.
* A program can be up to 928 bytes. FOR loops nest 6 deep, GOSUBs 8 deep,
  and parentheses (including function calls) 3 deep.
* `POKE` only writes RAM and WRAM, and `PEEK` reads 0 from I/O registers.
* A program is plain text, one numbered line per line, so `cat`, `edit` and
  `cp` work on it too. Lines are limited to 27 characters by the input line.
* `basic` with no file starts with an empty program, so `SAVE` before `BYE`.

### Famicom Data Recorder

The Famicom Data Recorder (HVC-008), or another cassette recorder, plugs
into the two tape jacks on the Family BASIC keyboard: the save jack goes to
the recorder's MIC input, and the load jack to its EAR output.

* **Saving.** Start the recorder recording, then type `tsave FILE`. The
  file goes onto the tape under its name. A 1 KB file takes about 8 seconds
  (2 of them leader and gap).
* **Loading.** Type `tload` and press PLAY. The next file on the tape is
  loaded and saved to the disk under its own name. With `tload FILE`, other
  files are skipped (`skipping NAME`) until FILE comes along. Press B to give
  up waiting.
* **From BASIC.** `CSAVE name` saves the program, and `CLOAD` or
  `CLOAD name` loads one.
* Errors are reported as `tape error` (the signal stopped) or
  `checksum error` (the data was damaged).

How it works:

* **Signal.** Bit 0 of `$4016` drives the recorder, and the recorder comes
  back on bit 1 of `$4016` while bit 2 is set (see the nesdev wiki's
  "Family BASIC Data Recorder" page). A 0 bit is one 2 kHz cycle and a 1
  bit is one 1 kHz cycle, sent most significant bit first.
* **Decoding.** The reader times each half cycle and adds the two halves of
  a bit together, so it doesn't matter whether the recorder inverts the
  signal or stretches one half of it. Bits are lined up by a slower sync
  cycle (about 667 Hz) after the leader, and the thresholds are scaled from
  the leader as it plays. So the tape can run 12% fast or slow, which covers
  tapes moved between NTSC, PAL and Dendy consoles.
* **Block format.** A block is a leader tone and sync, a header (`NT`, the
  name, the size and a header checksum), a short gap and sync, the data and
  a Fletcher checksum.
* **Timing.** The timing is done by counting CPU cycles, so NMI is off during
  a transfer. The screen doesn't update, the other tasks and the clock pause,
  and the Family BASIC keyboard isn't read while a transfer runs.
* `tests/tape_test.py` records the signal `tsave` produces and plays it back
  into the loader: at different speeds, inverted, with an uneven duty cycle,
  with every edge smeared the way the playback filter can, with jitter, two
  files in a row, damaged and cut short.
* These are NESOS's own tapes. Tapes made by Family BASIC use a different
  format and won't load.

### Scripts

A script is a file of commands, one per line; lines starting with `#` are
comments. Run it with `sh FILE`, and press B to stop it. A script can be up to
432 bytes (v1.7: 448; the last 16 bytes of its buffer hold XS-1's
settings), and scripts can't start other scripts.

If a file named `autorun` exists, it runs at boot, which is a handy way to
set the clock, pick a theme or start background programs. Hold any controller
button while the console boots to skip it.

```
> edit autorun
* theme 2
* run spin
* echo welcome back
* .
```

### Background programs

| Program | What it does |
|---------|--------------|
| `spin`  | spinner widget; sleeps between frames |
| `count` | a busy loop that never yields. The shell stays responsive because the kernel preempts it. |
| `tune`  | plays "Ode to Joy" on pulse channel 2 |
| `ball`  | a sprite bouncing over the terminal |

## Architecture

```
src/
  header.s     NES 2.0 header
  kernel.s     reset/boot, NMI, IRQ/BRK, scheduler, task API, pad driver,
               clock, VRAM planner, sound
  video.s      nametable shadow, text/number drawing, themes
  console.s    terminal: putc, scroll, print helpers, cursor
  keyboard.s   on-screen keyboard, getkey, readline
  famikey.s    Family BASIC keyboard (HVC-007) driver
  fs.s         NOSFS filesystem
  programs.s   clock task + user programs
  shell.s      command interpreter, parsing, command table + help text
  boot.s       boot screen and progress bar
  bios.s       BIOS setup screen, time formatting
  commands.s   file tools (new cp mv wc grep), scripts/autorun, numbers, game
  basic.s      BASIC interpreter
  tape.s       Famicom Data Recorder driver
  post.s       power-on self test (RAM and CPU)
  data.s       font, tables, strings, palettes, music
  diag.s       NES-Diag's banks and the code that starts it
diag/nesdiag.nes  NES-Diag, built from Trevor792221/NES-Diag
tools/mkfont.py   generates the 5x7 font + UI tiles (CHR)
tools/mkdiag.py   checks diag/nesdiag.nes and writes its vectors
tests/            emulator-driven end-to-end tests + hardware checks
```

### Memory map

| Range         | Use |
|---------------|-----|
| `$0000-$000F` | per-task scratch zero page (swapped on context switch) |
| `$0010-$003F` | kernel |
| `$0040-$0065` | shell |
| `$0080-$00FF` | BASIC: interpreter state, variables A-Z, expression stack. `$E0-$FD` is also the Data Recorder's (never both at once) |
| `$0100-$01FF` | stack, split into 6 task slices (idle 24 B, shell 80 B, clock 32 B, 3 × user 40 B) |
| `$0200-$02FF` | OAM shadow |
| `$0300-$03FF` | task table, dirty-row flags, VRAM plan, input queue, palette, line buffer |
| `$0400-$07FF` | 1 KB file/editor buffer (BASIC: program text, then GOSUB and FOR stacks from `$07A0`) |
| `$6000-$63BF` | nametable shadow (32×30) |
| `$63C0-$63EB` | Family BASIC keyboard scan buffers and character queue |
| `$63EC-$63FF` | far.s's count, each task's bank (`task_bank`), the nesp32 mailbox |
| `$6400-$7DFF` | NOSFS: header (two reserved bytes hold the BIOS settings), 16-entry directory, 48-entry FAT, 48 × 128-byte blocks |
| `$7E00-$7FAF` | running script (432 B) |
| `$7FB0-$7FBF` | XS-1's settings and test counters (`xs.s`) |
| `$7FC0-$7FFF` | grep pattern, previous command line |
| `$8000-$BFFF` | PRG bank 6: font, data, shell |
| `$C000-$FFFF` | PRG bank 7: kernel, BASIC |

PRG banks 0-1 hold NES-Diag's 32 KB of code and bank 2 its 8 KB of CHR.
Bank 3 is empty, bank 4 holds code run in a task's own bank (the `nesp32`
setup), and bank 5 holds text and tables.

### Tasks and context switching

The NMI runs once per frame:

1. It does all the vblank-critical PPU work.
2. It reads the controller, ticks the clock and wakes sleeping tasks.
3. It plans which rows to send during the next vblank.
4. It saves the interrupted task's registers, stack pointer and zero page
   `$00-$0F`, then resumes the next runnable task.

`BRK` takes the same path, so a task can yield or sleep at any point.
Critical sections hold `in_kernel` so that the scheduler won't switch tasks
while they run.

| Slot | Task |
|------|------|
| 0    | idle |
| 1    | shell |
| 2    | status-bar clock |
| 3-5  | user programs |

## Testing

`make test` covers four areas:

* **End-to-end tests.** They boot the ROM in the [cynes](https://github.com/Youlixx/cynes)
  emulator and type commands on the on-screen keyboard through emulated
  controller input. Then they check the screen, the files and the tasks,
  including persistence across reset and reboot.
* **NMI timing.** `tests/nmi_timing.py` checks the NMI's vblank cycle budget.
* **MMC1 power-on.** `tests/mmc1_boot.py` boots from every MMC1 power-on
  state.
* **Diagnostics.** `diag` and the BIOS `diagnostics` item must bring up
  NES-Diag's results screen exactly as NES-Diag shows it on its own
  cartridge, with all tests passed. RESET must come back to NESOS with the
  files kept.
* **BASIC.** Expressions, program flow, line editing, errors, `INPUT`,
  breaking with SELECT, and `SAVE`/`LOAD`/`basic FILE`, typed through the
  keyboard queue.
* **Data Recorder.** `tests/tape_test.py` plays the recorded save signal
  back into the loader under different conditions.
* **Family BASIC keyboard.** `tests/famikey_test.py` runs the driver against
  a model of the keyboard. The end-to-end suite also feeds characters through
  the keyboard queue into the shell.
* **ROM layout.** It checks the ROM layout and header.

These tests run on emulators and simulators. Before relying on NESOS, try it
on your own console and cartridge.
