# Writing a Ninten-dos 32 program

A program is a file on the console's disk in NXE format, written in 6502
assembly and built with ca65 and ld65 (the cc65 tools). The OS loads it into
RAM and runs it. Programs reach the OS only through the system call table
at `$FD00`, which stays where it is in every build.

| File | What it is |
|---|---|
| `sys.inc` | The system calls, the memory a program may use, and the hardware it may touch. |
| `nxe.cfg` | The ld65 configuration `mknxe.py` links with. |
| `../tools/mknxe.py` | Builds `PROGRAM.s` into `PROGRAM.nxe`. |
| `tools/tapewav.py` (beta branch) | Makes a WAV of a file, to load from tape with `tload`. |

## A program

```asm
.include "sys.inc"
.segment "CODE"

main:   lda #<hello             ; the entry is the label "main"
        ldx #>hello
        jsr SYS_PRINT
        rts                     ; or jmp SYS_EXIT

hello:  .byte "hello", KEY_NL, 0
```

```sh
python3 tools/mknxe.py --fg hello.s hello.nxe     # --fg: a foreground program
```

* **Background** programs (the default) are tasks. They run alongside the
  shell until they return, call `SYS_EXIT` or are killed. Each one gets a
  10-column cell on the status area (`SYS_LABEL`, `SYS_CELL`, `SYS_PUTXY`).
  Three can run at once, one in each user task (3, 4 and 5).
* **Foreground** programs (`--fg`) run in the shell's place, may print and
  read lines (`SYS_READLINE`, `SYS_NUMBER`), and hand the shell back when
  they end. They don't need a free task.

## Memory

* Up to 496 bytes of code and data together. A background program runs in
  its task's 512-byte slot (`$7800`, `$7A00` or `$7C00`). A foreground one
  runs in the shell's file buffer at `$0400`.
* The space after the code (segment BSS) is zeroed when the program starts.
* Zero page `$00-$0F` is the program's own, because every task has its own
  copy. `$08-$0F` (`local0`-`local7`) keep their values across system calls;
  `$00-$07` don't.
* The program can be loaded at any of those places, so `mknxe.py` links it
  twice, at `$1000` and `$2000`. Every byte that comes out `$10` apart is the
  high byte of one of the program's own addresses, and the loader corrects
  it. So refer to your own code and data only through whole addresses or
  their high bytes (`jmp label`, `lda table,x`, `ldx #>text`). Never compute
  them in other ways; `mknxe.py` stops with an error if you do.

## NXE format

All numbers are 16 bits, low byte first.

| Offset | What |
|---|---|
| 0 | `"NX"` |
| 2 | version (1) |
| 3 | flags: bit 0 = foreground |
| 4 | code length L |
| 6 | memory it needs M (L to 496) |
| 8 | entry, as an offset in the code |
| 10 | relocations R |
| 12 | the code: L bytes, as linked at `$1000` |
| 12 + L | R offsets into the code: add (load page − `$10`) to each byte |

## Getting it onto the console

* **nesp32:** `install NAME` downloads
  `https://raw.githubusercontent.com/Trevor792221/Ninten-dos32/program/NAME/NAME.nxe`.
  `install NAME URL` downloads from any http or https address. GitHub only
  serves raw files of a public repository, because the nesp32 can't sign in.
  A program is 768 bytes at most.
* **Tape:** `python3 tools/tapewav.py NAME.nxe NAME NAME.wav`, record the
  WAV onto a cassette, and on the console `tload NAME`.

Then type its name, or `run NAME`. `run` on its own lists the programs on
the disk, and `dir` shows them as `NAME.NXE`.
