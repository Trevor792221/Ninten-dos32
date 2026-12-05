# XS-1: external storage for Ninten-dos 32

[![Download firmware for a Pico](https://img.shields.io/badge/Download-Firmware%200.3%20for%20Pico%20(.uf2)-2f7d3b?style=for-the-badge&logo=raspberrypi)](https://github.com/Trevor792221/Ninten-dos32/raw/hardware/external-storage/downloads/xs1-0.3-pico.uf2)
[![Download firmware for a Pico 2](https://img.shields.io/badge/Download-Firmware%200.3%20for%20Pico%202%20(.uf2)-2f7d3b?style=for-the-badge&logo=raspberrypi)](https://github.com/Trevor792221/Ninten-dos32/raw/hardware/external-storage/downloads/xs1-0.3-pico2.uf2)

[![Download the wiring guide](https://img.shields.io/badge/Download-Wiring%20guide%20(PDF)-a0561b?style=for-the-badge&logo=adobeacrobatreader)](https://github.com/Trevor792221/Ninten-dos32/raw/hardware/external-storage/downloads/XS-1-wiring-guide.pdf)

XS-1 is a small board, a Raspberry Pi Pico and a microSD card, that plugs
into the Family BASIC keyboard's **data recorder jacks** with two audio
cables, where a tape recorder would go. Nothing is wired to the console
itself. Ninten-dos 32 sends it requests as a tone on the keyboard's SAVE
jack, and XS-1 answers into the LOAD jack. On the console its card is drive
`D:\`, and `jacktest` and `xs` test the link.

[![XS-1 wiring: the whole schematic](wiring.png)](wiring.png)

*The whole schematic. Click it for full size, or see [`wiring.svg`](wiring.svg).*

**Status:** the firmware builds for the Pico and the Pico 2, and its code is
tested on a computer. Nothing has been built or tried on real hardware yet.

## Getting started

1. **Build the board** with the [wiring guide](downloads/XS-1-wiring-guide.pdf):
   parts list, a schematic and a check for each stage, and what to measure
   before powering it.
2. **Flash the firmware:** hold the Pico's BOOTSEL button while plugging it
   into a computer, then copy the `.uf2` for your board onto the drive that
   appears.
3. **Wire the microSD module** and format a card FAT32. XS-1 keeps its files
   in a folder called `ND32`.

   [![Connecting the microSD module to the Pico](downloads/XS-1-card-wiring.png)](downloads/XS-1-card-wiring.png)
4. **Test it on the bench:** open the Pico's USB serial port and type `help`.
   With a cable from XS-1's LOAD-out jack to its SAVE-in jack, `loop` sends
   packets through the whole board and back.
5. **On the console** (Ninten-dos 32 build 18 or later, on the repo's
   [`beta`](https://github.com/Trevor792221/Ninten-dos32/tree/beta) branch):
   `jacktest`, `xs`, `xs speed`, then `dir D:\`.

## What's here

| | |
|---|---|
| [`downloads/`](downloads/) | the firmware for a Pico and a Pico 2 (`.uf2`), the wiring guide (PDF), and the card's wiring as a picture |
| [`SPEC.md`](SPEC.md) | the spec: the hardware, and XSP, its protocol on the tape jacks |
| [`wiring.png`](wiring.png), [`wiring.svg`](wiring.svg) | the whole schematic on one sheet, as a picture and as a drawing |
| [`firmware/xs1/`](firmware/xs1/) | the firmware's source, how to build it, its serial commands and tests |
| [`guide/`](guide/) | the wiring guide's source: `python3 guide/make_guide.py` makes the PDF, `wiring.svg` and `wiring.png` |

The ROM, Ninten-dos 32, is on the
[`beta`](https://github.com/Trevor792221/Ninten-dos32/tree/beta) branch.
