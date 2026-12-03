# count: a Ninten-dos 32 program

Counts as fast as it can and never sleeps or yields, so you can watch the scheduler take the CPU away from it every frame (preemption). The count is shown as 4 hex digits.

| | |
|---|---|
| File | [`count.nxe`](count.nxe), 54 bytes |
| Kind | background |
| Needs | Ninten-dos 32 build 12 or later (system call API 1) |

This branch holds the program alone: its source, the build tool and the
SDK it's built against. The OS is on the
[`beta`](../../tree/beta) branch.

## Putting it on the console

* **With a nesp32 on Wi-Fi:** type `install count`. That downloads
  `count.nxe` from this branch and saves it to the disk. GitHub only serves
  the file while the repository is public, because the nesp32 can't sign
  in. Otherwise use `install count URL`, with any http or https address the
  file is at.
* **From tape:** on the `beta` branch, run
  `python3 tools/tapewav.py count.nxe count count.wav`. Record the WAV onto a
  cassette and type `tload count`.

Then type `count`, or `run count`. It starts as a task (3, 4 or 5) and runs until `kill N` (see `ps`).

## Building it

```sh
make            # count.nxe, with cc65 (ca65, ld65) and Python 3
```

`tools/mknxe.py` assembles `count.s` twice, at `$1000` and `$2000`. The bytes
that differ are the ones the loader corrects for wherever it puts the
program. `sdk/README.md` explains the format and the system calls in
`sdk/sys.inc`.
