# ball: a Ninten-dos 32 program

A sprite bouncing around the terminal, a pixel a frame. It uses sprite (task + 8), which the OS hides again when the program ends.

| | |
|---|---|
| File | [`ball.nxe`](ball.nxe), 138 bytes |
| Kind | background |
| Needs | Ninten-dos 32 build 12 or later (system call API 1) |

This branch holds the program alone: its source, the build tool and the
SDK it's built against. The OS is on the
[`beta`](../../tree/beta) branch.

## Putting it on the console

* **With a nesp32 on Wi-Fi:** type `install ball`. That downloads
  `ball.nxe` from this branch and saves it to the disk. GitHub only serves
  the file while the repository is public, because the nesp32 can't sign
  in. Otherwise use `install ball URL`, with any http or https address the
  file is at.
* **From tape:** on the `beta` branch, run
  `python3 tools/tapewav.py ball.nxe ball ball.wav`. Record the WAV onto a
  cassette and type `tload ball`.

Then type `ball`, or `run ball`. It starts as a task (3, 4 or 5) and runs until `kill N` (see `ps`).

## Building it

```sh
make            # ball.nxe, with cc65 (ca65, ld65) and Python 3
```

`tools/mknxe.py` assembles `ball.s` twice, at `$1000` and `$2000`. The bytes
that differ are the ones the loader corrects for wherever it puts the
program. `sdk/README.md` explains the format and the system calls in
`sdk/sys.inc`.
