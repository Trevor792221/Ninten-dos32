#!/usr/bin/env python3
"""Copy bank 6's tables and its NMI code to banks 3 and 4 (see src/banks.s).

While a task runs code in bank 4, the NMI and bank 7's routines still read
bank 6's addresses: its FONT and RODATA ($8000 to where RODATA ends, which
must be where bank 4's own code starts) and NMI6 ($BD00-$BFDF, btkbd.s).
So bank 4 has the same bytes there.
Usage: dupbank.py ROM MAP   (the ROM is changed in place)"""
import re, sys
rom_path, map_path = sys.argv[1:3]
seg = {}
for line in open(map_path):
    m = re.match(r'(\w+)\s+([0-9A-F]{6})\s+([0-9A-F]{6})\s+[0-9A-F]{6}', line)
    if m:
        seg.setdefault(m.group(1), (int(m.group(2), 16), int(m.group(3), 16) + 1))
if seg['RODATA'][1] != 0x94EA:
    sys.exit("dupbank: RODATA ends at $%04X, not $94EA: change DUP4 in cfg/nesos.cfg" % seg['RODATA'][1])
if 'NMI6' in seg and not (0xBD00 <= seg['NMI6'][0] and seg['NMI6'][1] <= 0xBFE0):
    sys.exit("dupbank: NMI6 is not inside $BD00-$BFDF")
rom = bytearray(open(rom_path, 'rb').read())
H, B = 16, 0x4000
for bank in (3, 4):
    for lo, hi in ((0x8000, 0x94EA), (0xBD00, 0xBFE0)):
        a, b = lo - 0x8000, hi - 0x8000
        rom[H + bank * B + a:H + bank * B + b] = rom[H + 6 * B + a:H + 6 * B + b]
open(rom_path, 'wb').write(rom)
print("dupbank: bank 6 $8000-$94E9 and $BD00-$BFDF copied to banks 3 and 4")
