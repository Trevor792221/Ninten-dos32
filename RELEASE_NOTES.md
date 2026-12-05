## Ninten-dos 32 build 18

### New: `D:\`, the SD card in XS-1

XS-1's firmware (0.3, on the `hardware/external-storage` branch) keeps
files on a microSD card. Its card is drive `D:\` now:

* **`dir D:\`** lists the card's files (its `/ND32/` folder), their sizes and
  the card's free space. `ls D:` too.
* **`type D:\NAME`** shows a file as text (`cat` too).
* **`cp D:\NAME [NAME]`** copies from the card to C:\, and **`cp NAME D:\[NAME]`**
  from C:\ to the card. A program goes to the card as `NAME.NXE`, anything
  else as `NAME.TXT`, unless the name says otherwise. A file already there
  is replaced, on either drive, as `cp` does on C:\.
* **`del D:\NAME`** and **`ren D:\OLD NEW`** (`rm`, `mv` too). A new name with
  no extension keeps the old one's.
* **`run D:\NAME`** runs a program of up to 512 bytes straight from the card.
* `D:\NAME` with no extension finds `NAME`, `NAME.NXE` or `NAME.TXT` (`run`
  tries `.NXE` first). C:\ names have no extension: `GAME.NXE` comes over
  as `game`.
* **A copy to C:\ can't leave it half done.** It goes into blocks of its
  own and becomes the file once all of it has come. If it fails, or C:\
  has no room for it, C:\ is left as it was. (When C:\ only has room once
  the old copy is gone, the old copy goes first, as `cp` on C:\ does.)
* **Files on the card get the right date:** the console sends XS-1 the
  nesp32's clock after its hello.
* Errors are said in words: `D:\ has no card`, `D:\: file not found`,
  `D:\: the card is full`, `no XS-1: no answer on LOAD`, `C:\ is full (df)`.
* The commands work from any folder. `help` has an `XS-1:` line.

### Changed

* **Bank 3 holds code now.** The `nesp32` setup screen moved there from
  bank 4 to make room for `D:\` next to the XSP driver. Bank 3 starts with
  the same copy of bank 6's tables as bank 4, and has the NMI's code at
  `$BD00`. `tools/check_ovl.py` also checks that neither overlay bank calls
  the other's code. Banks 0-2 are v1.7's byte for byte.
* `D:\` uses the last 256 bytes of the file buffer (`$0700-$07FF`) while a
  command runs, which the XSP driver leaves alone. No other RAM.

### Tested

* `tests/drive_d_test.py` runs the `D:\` commands on py65 against
  `xs_test.py`'s model of XS-1, with the spec's file commands on a card
  added (checked against XS-1's firmware): listings longer than one reply,
  copies both ways with exact contents, a lost reply mid-copy, a full C:\
  left as it was, replacing on both drives, rename, delete, `run`, a
  program too big to run, a file not found, no card, no XS-1, and the date.
* `tests/xs_shell_test.py` runs each `D:\` command at the prompt in the cynes
  emulator with no XS-1, and checks that C:\'s `cp`, `type` and `del` are as
  before.
* All the other tests still pass.
* **Not yet tried with a real XS-1**, nor its firmware on a Pico.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build18.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `AFA68A32` |
| SHA-1 | `ea8ab96e46346021477d25ab382e703b4daa95e7` |

---

## Ninten-dos 32 build 17

### New: the RAM is really counted at power-on

Before, the self test checked every byte of 2 KB of internal RAM and 8 KB
of cartridge RAM, but the sizes it showed were fixed text. Now they're
found (`memsize.s`), so a console with expanded internal RAM shows it, and
cartridge RAM that's smaller than it should be is caught.

* **Internal RAM: 2, 4 or 8 KB.** Each 2 KB part of `$0000-$1FFF` gets a
  marker, the last part first. A part that still holds its own marker is
  real RAM, not the part below it repeated, as a stock NES's 2 KB is. The
  markers only ever land on `$003F`, a byte nothing uses yet.
* **The expansion is tested too:** RAM past `$07FF` gets the same tests as
  the first 2 KB (`$55` and `$AA` in every byte, then a value of its own in
  every byte, which catches two addresses on one byte). A fault stops the
  console with `internal RAM error at $1200` and the like.
* **Cartridge RAM must be all 8 KB.** A smaller chip repeated stops the
  console with `cartridge WRAM error at $6800`. The markers are put back,
  so the disk is untouched.
* **The boot screen, the BIOS and the shell's first line show what was
  found:** `ram ........ 8K ok`, `ram           8192 bytes ok` and
  `RAM 16K` on a console with 8 KB inside. A stock console shows what it
  did before.
* Ninten-dos 32 still uses only the first 2 KB of internal RAM itself.

### Tested

* `tests/memsize_test.py` boots the ROM on py65 with MMC1 and 2 KB
  (repeated), 4 KB and 8 KB of internal RAM, a stuck byte and two aliased
  pages in the expansion, 2 KB of cartridge RAM, and checks the disk's bytes
  are the same after the self test.
* `tests/mmc1_boot.py` (all 256 mapper power-on states) runs in `make test`
  now.
* All the other tests still pass.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build17.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `895162C9` |
| SHA-1 | `6f506cec32cd312fddfcae1abd030bd6baaae733` |

---

## Ninten-dos 32 build 16

### Fixed: XS-1 and the Bluetooth keyboard shared 16 bytes

Build 15 kept XS-1's settings and test counters at `$65F0-$65FF`. Build 14's
Bluetooth keyboard already used those bytes for the keys it receives. So
typing on a Bluetooth keyboard (even typing the `xs` command itself) could
reset XS-1's timing profile, or in capitals scramble it, and running `xs`
could garble keys not yet taken.

* XS-1's 16 bytes are now the last 16 of the script buffer, `$7FB0-$7FBF`.
* **A script can be up to 432 bytes** (it was 448); a longer one gets
  `script too big (max 432)`.
* `nesos.inc` now lists every part of `$6540-$65FF` and defines the
  keyboard's buffer (`BK_BUF`), so it can't look spare again.
* XS-1's settings start from the defaults once after updating, because
  they're in a new place.

### Tested

* A 432-byte script runs and a 433-byte one is refused, with `$7FB0-$7FBF`
  untouched (`tests/test_nesos.py`).
* 21 keys from a Bluetooth keyboard leave `$7FB0-$7FBF` untouched
  (`tests/nesp_test.py`).
* `tests/xs_test.py` now takes XS-1's addresses from `nesos.inc` instead of
  its own copy of them, and passes.
* All the other tests still pass.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build16.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `E28CCB58` |
| SHA-1 | `363271dba4d33077323f27054e20ecef8b157c1f` |

---

## Ninten-dos 32 build 15

### New: speed tests for XS-1 on the tape jacks

XS-1 is a storage board for the Family BASIC keyboard's data recorder jacks
(SAVE and LOAD), with its own protocol, XSP. Its spec, wiring and
speed-test firmware are on the `hardware/external-storage` branch. This
build has the console's side of the speed tests.

* **`jacktest`** is NESOS's `linktest`, renamed: it times the tones played
  into LOAD and prints each one's frequency, skew and jitter. It first asks
  XS-1 to play them; with no XS-1 it listens for a phone, as before.
  `jacktest wide` adds 13, 16, 19 and 22 kHz.
* **`jacktest out`** plays the same tones on SAVE (OUT0), and XS-1 sends back
  what it measured. Nothing has measured that direction before.
* **`xs`** says hello to XS-1: its firmware, whether it has a card, and the
  timing both ways.
* **`xs speed [N]`** reads N blocks of 512 bytes from XS-1 (default 10, up
  to 30) and checks every byte; **`xs echo [N]`** sends 512 bytes and gets
  them back. Both print good and bad blocks, how many were sent again, the
  time XS-1's clock measured, and bytes a second.
* **`xs stream [N]`** reads the blocks XS-1's `stream` command sends on its
  own, with no requests.
* **`xs stats`** shows what XS-1 has lost, and at which step.
* **`xs profile 0|1`** or **`xs profile B E D`** sets the timing from XS-1 to
  the console; **`xs up B D`** sets the console's own sending timing.

How it works: every half cycle carries 2 bits by its length. The console
reads with a 16-cycle polling loop and a table from count to symbol, built
from the timing, and sends with cycle-counted delays (every half exactly
`5 n + 33` cycles). `$4016` bit 2 stays set for the whole session. The NMI is
off for a session, as for tape, so the clock catches up at the nesp32's next
resync.

### Fixed

* **`tload` and `CLOAD` on a real keyboard.** To check B, v1.7 strobed the
  pad with `$4016` bit 2 clear, which switches the keyboard's recorder input
  off; on a real keyboard it then reads wrong for about a millisecond, so
  the loaders never found the signal (NESOS v1.10 found and fixed this). The
  strobe now keeps bit 2 set, and B is read every 4th time the search
  restarts.

### Changed

* bank 4's code (`OVL`) starts on a page boundary, so the timed loops can be
  kept on one page each. jacktest's 256-sample input copier is in bank 5,
  run with `call_far`. `TAPE.SYS` includes `xs.s`.

### Tested

* `tests/xs_test.py` runs the driver on py65 against a model of XS-1 that
  decodes the console's edges and answers at exact cycles: HELLO, 512-byte
  PATTERN in both profiles at every phase of the polling loop, ECHO at two
  up timings with every half checked to the cycle, a lost reply sent again,
  no XS-1, SETPROFILE, edge wobble, and bit 2 never cleared.
* `tests/xs_shell_test.py`: the commands, their help, and what they say
  with no XS-1, in cynes. All the other tests still pass.
* Not yet tried on a real console with XS-1. XS-1's firmware needs its
  `TIME` command (firmware 0.2, on the hardware branch) for `xs speed` and
  `xs echo`.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build15.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `24717CF8` |
| SHA-1 | `55aac86542bbd9cb1e93cb460f5f44c3906fee11` |

---

## Ninten-dos 32 build 14

### New: a Bluetooth keyboard

* **A keyboard paired with the nesp32 types in Ninten-dos 32:** at the
  prompt, in BASIC and in the editor, as the Family BASIC keyboard does.
  Pair one with `nesp32`, then `pair a keyboard`.
* Its arrows, Escape, Ctrl+Enter and Ctrl+Escape are the controller's D-pad,
  B, START and SELECT, as on nesp32's own cartridge, so they work in menus
  too (the setup screen, `view`). Tab types a space.
* Every hello now asks for the nesp32's KBD service. Its state is asked for
  every 2 seconds until a keyboard is connected, then its keys every third
  frame. The worst frame is 12,784 cycles of 29,780.
* No key is lost. The keys are asked for only once the last ones are all
  in the queues, so what's typed while the console is busy waits on the
  nesp32. A reply that's lost is asked for again with `nesp_again`, which
  gets the same keys.
* A firmware with no KBD service gets a hello again without it, and the
  clock and `install` work as before.
* It needs a StickS3 and a Bluetooth LE keyboard. A StickC Plus2 has no
  Bluetooth keyboard.

### Changed

* **`view`'s viewer runs from bank 4 now**, like the `nesp32` setup screen.
  That left room at the end of bank 6 for the keyboard's NMI code (`NMI6`,
  `$BD00`), which bank 4 has a copy of, because the NMI can come while
  either bank is in.
* `tools/check_ovl.py` (run by `make test`) checks from ld65's debug file
  that no code in bank 4 uses bank 6's own code or data.
* `NESP32.SYS` now includes the keyboard's code.

### Tested

* `tests/nesp_test.py` has a model nesp32 with a keyboard: typing, more
  keys than the queue holds, a busy console, the controller keys, a lost
  reply, a keyboard asleep, and a firmware with no KBD.
* All the other tests still pass, and `view` passes its tests from bank 4.
* Not yet tried on a real console, nesp32 or keyboard.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build14.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `A2D408D3` |
| SHA-1 | `5d7aa34c3510c045d5e11970f5a0123233ab6e2b` |

---

## Ninten-dos 32 build 13

### New: `nesp32`, the nesp32's setup on the console

* **Wi-Fi and a Bluetooth keyboard, with no other ROM.** `nesp32` opens a
  setup screen with the Wi-Fi state (the network, its address and signal)
  and the keyboard's, and a menu:
  * **join a network:** the nesp32 scans, you choose one (`*` has a
    password) and type its password on the on-screen keyboard. A password
    longer than a line goes in pieces; an empty line ends it. The screen
    then follows the join until it's joined or says why it failed (`failed:
    password`, `not found`).
  * **join one by its name,** for a hidden network.
  * **pair a keyboard:** put it in pairing mode, choose it from the list.
  * **forget the network** and **forget the keyboard**, after `sure?`.

  Up and down choose, A does it, B leaves. It uses the firmware's `NET` and
  `KBD` services, as nesp32's own Setup ROM does. The nesp32 keeps the
  network and the keyboard over power-off. Bluetooth is on only while the
  screen is open: the hello asks for `KBD` only then.
* The password is sent to the nesp32 in pieces of 24 bytes and wiped from
  the console's RAM straight after.
* A request with no reply is sent again with `nesp_again`, which the nesp32
  answers without doing it twice.
* `help nesp32` explains it, and `help` has a `setup:` line.

### Changed

* **Bank 4 holds code now.** Each task has its own bank at `$8000`, put back
  by the task switch; `call_far` runs a routine in another bank for the task
  that calls it. Bank 4 starts with a copy of bank 6's font and tables, so
  the NMI and the other tasks run as before while one task is in bank 4.
  The setup screen (2.8 KB) is there, and about 8 KB of bank 4 is free.
  Every MMC1 switch now starts by resetting the mapper's shift register.
* **The nesp32 mailbox:** a task leaves a request, the NMI makes the exchange
  in its usual place and leaves the reply. Its worst frame is 13,185 cycles.
* `NESP32.SYS` in `C:\SYSTEM` now includes the setup, in bank 4.
* v1.7's code is still at its v1.7 addresses: `tools/check_v17.py` finds 75
  patched runs (one of them the task switch's new `jsr sw_bank`, in place of
  `lda task_sp,x`). Banks 0-3 are v1.7's byte for byte; bank 4 is no longer
  empty.

### Tested

* `tests/setup_test.py` runs the setup screen with a model nesp32 that has
  `NET` and `KBD`, written from nesp32's `docs/PROTOCOL.md`: joining from a
  scan, a wrong password, an open network by name, a 27-character name with
  a 63-character password in pieces, pairing a keyboard (after a `BUSY`),
  forgetting and not forgetting, and no nesp32.
* `tests/nav_test.py` opens it in the cynes emulator, on its MMC1, with no
  nesp32, and checks the shell, the clock task and bank 6 are fine after.
* Not yet tried on a real console or a real nesp32.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build13.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `D9E93192` |
| SHA-1 | `11ea490b61fbbfe147081427be585b7c29e2098c` |

---

## Ninten-dos 32 build 12

### New: programs load from the disk

* **Programs are files.** A program is now a file on the disk in NXE
  format, not code in the ROM. Type its name, or `run NAME`, to start it.
  `run` on its own lists them, and `dir` shows them as `NAME.NXE`.
* **Background programs** are tasks: up to three, each in its own 512-byte
  slot of the cartridge's RAM, relocated to wherever it's loaded. `kill`
  ends one and frees its slot, and so does the program returning or calling
  `SYS_EXIT`.
* **Foreground programs** run in the shell's place and can read what you
  type. They don't need a free task.
* **A fixed system call table** at `$FD00` (18 calls) is a program's only way
  into the OS, and stays where it is in every build. `sdk/` has `sys.inc`
  and how to write a program. `tools/mknxe.py` builds one.
* **`install NAME`** downloads a program with the nesp32 from its branch of
  this repository (`install NAME URL`: from anywhere) and saves it.
* **`tools/tapewav.py`** makes a WAV of a file in the form `tsave` writes,
  to load with `tload`.

### Removed from the ROM

* **spin, count, tune, ball and guess.** Each is a program on its own branch
  now (`program/<name>`), with its source and the built `.nxe`:

  | Program | Size | Kind |
  |---|---|---|
  | spin | 64 bytes | background |
  | count | 54 bytes | background |
  | tune | 220 bytes | background |
  | ball | 138 bytes | background |
  | guess | 224 bytes | foreground |

  `guess`'s place in the command table is `install` now.
* BASIC stays built in: it's 3 KB, and a program can be 496 bytes at most.

### Changed

* **The disk is 36 blocks (4.5 KB) in place of 48 (6 KB).** The last 12
  blocks are the three program slots now. A v1.7 disk that doesn't use them
  is kept. One that does is formatted once, at the first boot of this
  build. `df` says `/36`.
* The nesp32's hello now also asks for its HTTP service. A reply is now
  waited for 4.15 ms, as nesp32's netplay ROMs do, in place of 8.3 ms. The
  worst frame of a download is 20,730 cycles of 29,780.
* The new code is in the space of v1.7 code that no longer runs: the old
  BIOS screen, the old keyboard scan, `run`, `guess` and the demos. Every
  v1.7 routine that's still used is at its v1.7 address.
  `tools/check_v17.py` lists the changed bytes (75 runs), and banks 0-4 are
  v1.7's byte for byte.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build12.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `87DF94BF` |
| SHA-1 | `fa84367852cc94e0bba741ef92b252dc4687f62a` |

---

## Ninten-dos 32 build 11

### New

* **The ROM's folders are its real addresses.** Every file in `C:\SYSTEM`,
  `C:\APPS` and `C:\DIAG` is now the ROM's own bytes for that part of the OS,
  as address ranges worked out from the build. `dir` shows where each starts
  (`KERNEL   SYS 7:C577   2525`), and `type` lists every range a file takes.
  `C:\BIN`'s commands show where their code starts.
* **`C:\ROM`:** BANK0.BIN to BANK7.BIN, the whole 128 KB ROM.
* **`view`: a hex and 6502 assembly viewer.**
  * `view kernel.sys` opens a file. `view 7:C000` or `view $C000` opens a
    ROM address, and `view $0300` or `view $6400` opens RAM or the
    cartridge's RAM.
  * Every line shows the real bank and address.
  * A switches between hex and disassembly. Up and down move a line, left
    and right move a page, and B leaves.

### Changed

* Bank 5 (empty in v1.7) now holds Ninten-dos 32's text and tables, read by
  switching it in for a moment (with NMIs held off meanwhile).
* The nesp32 link's CRC uses a 32-byte table in place of a 512-byte one,
  which leaves room in bank 7. Its worst frame is now 20,571 cycles of
  29,780 (was 19,177).
* The sizes in `C:\SYSTEM` are now the exact ranges each part takes. So
  KERNEL.SYS now includes the reset stubs at the end of every bank, and
  BOOT.SYS no longer counts the 16-byte iNES header, which isn't in any bank.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build11.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `99555FF7` |
| SHA-1 | `d01e891df2a265d94a4aa61d62fafff66f4bcbea` |

v1.7's code is still at its v1.7 addresses (22 same-size patches). Banks 0-4
are v1.7's byte for byte.

---

## Ninten-dos 32 build 10 (beta 3)

From this build on, every beta build has a number in its file name and in
`ver` (`NINTEN-DOS 32 beta build 10`), one more for each new build.

### New: folders, as in cmd

* **The prompt shows where you are:** `C:\>`, `C:\SYSTEM>`.
* **`cd`** works the way it does in cmd: `cd system`, `cd ..`, `cd \`, `cd\bin`,
  `cd C:\APPS`. On its own, `cd` prints where you are.
* **`dir`** lists a folder, cmd style, with sizes and the free space
  (`dir /w` puts two to a line). **`tree`** shows the folders (`tree /f`: and
  their files).
* **What makes up the OS:**

  | Folder | What's in it |
  |---|---|
  | `C:\` | the four folders, and your own files (the battery-RAM disk) |
  | `C:\SYSTEM` | KERNEL.SYS, POST.SYS, BOOT.SYS, BIOS.SYS, VIDEO.SYS, CONSOLE.SYS, KEYBOARD.SYS, FAMIKEY.SYS, NESP32.SYS, FS.SYS, TAPE.SYS, SHELL.SYS, CLOCK.SYS, FONT.CHR, STRINGS.DAT |
  | `C:\BIN` | every shell command as a .COM file (46) |
  | `C:\APPS` | BASIC.EXE, SPIN.PRG, COUNT.PRG, TUNE.PRG, BALL.PRG |
  | `C:\DIAG` | NESDIAG.NES |

  Each size is the number of ROM bytes that part really takes, counted from
  the build (KERNEL.SYS is 2,218 bytes and SHELL.SYS 10,219, for example).
  `type kernel.sys` says what a part does; `type ls.com` shows the command's
  help. Typing a program's name in `C:\APPS` runs it, and `nesdiag` in
  `C:\DIAG` starts NES-Diag.
* The folders are read-only. Commands that use your files (`new`, `edit`,
  `rm`, `cp`, `mv`, `wc`, `grep`, `format`, `sh`, `tsave`, `tload`,
  `echo ... > FILE`, `basic FILE`) work in `C:\` only, and elsewhere they say
  `access denied`. `ls` in `C:\` is still v1.7's listing; `dir` is the new
  one everywhere.
* `help` lists `cd dir tree date`, and `help cd` (or `tree`, `date`, `dir`)
  explains each.

### Changed

* A command line now stops where the screen does, so it never wraps under a
  longer prompt.

### Download

| File | What it is |
|------|------------|
| **`ninten-dos32-build10.nes`** | The ROM. Mapper 1 (MMC1 / SNROM), 128 KB PRG, 8 KB CHR-RAM, 8 KB battery PRG-RAM. |

| | |
|---|---|
| Size | 131,088 bytes |
| CRC32 | `7779773C` |
| SHA-1 | `662c3d2e3597d5c3f8522afcd8fdcef42534665c` |

v1.7's code is still at its v1.7 addresses. The folders add 6 same-size
patches (the prompt, the command lookup, readline's limit and help): 22 in
all, listed by `tools/check_v17.py`.

---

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
