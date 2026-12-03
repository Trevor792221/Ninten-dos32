# guess: a Ninten-dos 32 program

Guess the number (1-100). It runs in the foreground: it reads your guesses in the shell's place, says "too low" or "too high", and ends when you get it or type `q`.

| | |
|---|---|
| File | [`guess.nxe`](guess.nxe), 224 bytes |
| Kind | foreground |
| Needs | Ninten-dos 32 build 12 or later (system call API 1) |

This branch holds the program alone: its source, the build tool and the
SDK it's built against. The OS is on the
[`beta`](../../tree/beta) branch.

## Putting it on the console

* **With a nesp32 on Wi-Fi:** type `install guess`. That downloads
  `guess.nxe` from this branch and saves it to the disk. GitHub only serves
  the file while the repository is public, because the nesp32 can't sign
  in. Otherwise use `install guess URL`, with any http or https address the
  file is at.
* **From tape:** on the `beta` branch, run
  `python3 tools/tapewav.py guess.nxe guess guess.wav`. Record the WAV onto a
  cassette and type `tload guess`.

Then type `guess`, or `run guess`. The shell carries on when it ends.

## Building it

```sh
make            # guess.nxe, with cc65 (ca65, ld65) and Python 3
```

`tools/mknxe.py` assembles `guess.s` twice, at `$1000` and `$2000`. The bytes
that differ are the ones the loader corrects for wherever it puts the
program. `sdk/README.md` explains the format and the system calls in
`sdk/sys.inc`.
