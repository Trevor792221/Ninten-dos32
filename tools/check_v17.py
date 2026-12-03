#!/usr/bin/env python3
"""Check that Ninten-dos 32 keeps NESOS v1.7's code at v1.7's addresses.

    python3 tools/check_v17.py build/nesos.nes tests/ref/nesos-v1.7.nes

NESOS v1.8 moved v1.7's code by a few bytes and stopped booting on a real
console, so Ninten-dos 32 changes v1.7's code only by same-size patches and
adds its own after it. This lists every byte that differs inside v1.7's
used range of each bank (banks 0-3 must not differ at all; banks 4 and 5
were empty in v1.7 and hold Ninten-dos 32's code and tables), grouped into
runs, with the nearest label, so each run can be checked against the
patches the source names ("v1.7:" comments).
"""
import re
import sys

BANK = 0x4000
# v1.7's used ranges: bank 6 $8000-$B5A9 (FONT, RODATA, SHELL), bank 7
# $C000-$E734 (CODE, BASIC) and every bank's reset stub at $FFE0.
USED = {6: [(0x0000, 0x35AA)], 7: [(0x0000, 0x2735)]}


def labels(path):
    out = []
    try:
        for line in open(path):
            m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
            if m:
                out.append((int(m.group(1), 16), m.group(2)))
    except OSError:
        pass
    return sorted(out)


def near(lbl, addr):
    best = None
    for a, name in lbl:
        if a <= addr and not name.startswith('@'):
            best = (a, name)
    return "%s+%d" % (best[1], addr - best[0]) if best else "?"


def main(new, old, lblpath="build/nesos.lbl"):
    a = open(new, 'rb').read()[16:]
    b = open(old, 'rb').read()[16:]
    assert len(a) == len(b) == 8 * BANK
    bad = 0
    for bank in range(4):
        if a[bank * BANK:(bank + 1) * BANK] != b[bank * BANK:(bank + 1) * BANK]:
            print("bank %d differs from v1.7" % bank)
            bad += 1
    for bank in range(4, 8):
        if a[bank * BANK + 0x3FE0:(bank + 1) * BANK] != b[bank * BANK + 0x3FE0:(bank + 1) * BANK]:
            print("bank %d's reset stub differs" % bank)
            bad += 1
    lbl = labels(lblpath)
    runs = []
    for bank, ranges in USED.items():
        base = 0x8000 if bank == 6 else 0xC000
        for lo, hi in ranges:
            i = lo
            while i < hi:
                if a[bank * BANK + i] != b[bank * BANK + i]:
                    j = i
                    while j < hi and a[bank * BANK + j] != b[bank * BANK + j]:
                        j += 1
                    runs.append((bank, base + i, j - i))
                    i = j
                else:
                    i += 1
    for bank, addr, n in runs:
        print("bank %d $%04X %2d bytes  %s" % (bank, addr, n, near(lbl, addr)))
    print("%d patched runs in v1.7's code; banks 0-3 and stubs %s"
          % (len(runs), "identical" if not bad else "DIFFER"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
