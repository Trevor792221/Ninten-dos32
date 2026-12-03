#!/usr/bin/env python3
"""Build a Ninten-dos 32 program (an NXE file) from its 6502 source.

    python3 mknxe.py [--fg] [-I SDK_DIR] PROGRAM.s PROGRAM.nxe

The program is assembled with ca65 and linked with ld65 (cc65) twice, with
SDK_DIR/nxe.cfg: once at $1000 and once at $2000.  Where the two differ by
exactly $10, the byte is the high byte of one of the program's own
addresses: a relocation.  Any other difference is an error.  Its entry is
the label "main".  --fg makes it a foreground program (it runs in the
shell's place and may read lines).

NXE format (all 16-bit numbers low byte first):

    0   "NX"            2   version (1)        3   flags (bit 0: foreground)
    4   code length L   6   memory it needs M  8   entry offset
    10  relocations R   12  the code (L bytes, assembled at $1000)
    12+L  R offsets into the code: add (slot page - $10) to each byte
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile

ORG_A, ORG_B = 0x1000, 0x2000
PROG_MAX = 496


def link(src, sdk, org, tmp):
    obj = os.path.join(tmp, 'p.o')
    out = os.path.join(tmp, 'p%04x.bin' % org)
    lbl = os.path.join(tmp, 'p%04x.lbl' % org)
    subprocess.run(['ca65', '-g', '-I', sdk, '-o', obj, src], check=True)
    subprocess.run(['ld65', '-C', os.path.join(sdk, 'nxe.cfg'), '-S', '$%04X' % org,
                    '-o', out, '-Ln', lbl, obj], check=True)
    labels = {}
    for line in open(lbl):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            labels[m.group(2)] = int(m.group(1), 16)
    return open(out, 'rb').read(), labels


def build(src, sdk, fg=False):
    with tempfile.TemporaryDirectory() as tmp:
        a, la = link(src, sdk, ORG_A, tmp)
        b, lb = link(src, sdk, ORG_B, tmp)
    if len(a) != len(b):
        raise SystemExit('the two links differ in length')
    if 'main' not in la:
        raise SystemExit('no "main" label: the program\'s entry')
    relocs = []
    for i, (x, y) in enumerate(zip(a, b)):
        if x == y:
            continue
        if (y - x) & 0xFF != 0x10:
            raise SystemExit('byte %d is not relocatable ($%02X vs $%02X): only whole '
                             'addresses (or their high bytes) can refer to the program' % (i, x, y))
        relocs.append(i)
    code_len = len(a)
    mem = code_len
    if '__BSS_SIZE__' in la and la.get('__BSS_SIZE__', 0):
        mem = la['__BSS_RUN__'] + la['__BSS_SIZE__'] - ORG_A
    if mem > PROG_MAX:
        raise SystemExit('%d bytes: a program has %d at most' % (mem, PROG_MAX))
    entry = la['main'] - ORG_A
    head = b'NX' + bytes([1, 1 if fg else 0])
    for v in (code_len, mem, entry, len(relocs)):
        head += bytes([v & 0xFF, v >> 8])
    out = head + a + b''.join(bytes([r & 0xFF, r >> 8]) for r in relocs)
    return out, code_len, mem, len(relocs)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fg', action='store_true')
    ap.add_argument('-I', dest='sdk', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'sdk'))
    ap.add_argument('src')
    ap.add_argument('out')
    args = ap.parse_args()
    data, code_len, mem, nrel = build(args.src, args.sdk, args.fg)
    with open(args.out, 'wb') as f:
        f.write(data)
    print('%s: %d bytes (code %d, memory %d, %d relocations%s)'
          % (args.out, len(data), code_len, mem, nrel, ', foreground' if args.fg else ''))


if __name__ == '__main__':
    main()
