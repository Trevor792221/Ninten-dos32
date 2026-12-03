#!/usr/bin/env python3
"""Copy bank 6's FONT and RODATA to the start of bank 4 (see src/banks.s).

While a task runs code in bank 4, the NMI and bank 7's routines still read
their tables at bank 6's addresses: so bank 4 has the same bytes there.
Usage: dupbank.py ROM MAP   (the ROM is changed in place; the map says
where RODATA ends, which must be where bank 4's own code starts)"""
import re, sys
rom_path, map_path = sys.argv[1:3]
end = None
for line in open(map_path):
    m = re.match(r'RODATA\s+([0-9A-F]{6})\s+([0-9A-F]{6})', line)
    if m:
        end = int(m.group(2), 16) + 1
        break
if end != 0x94EA:
    sys.exit("dupbank: RODATA ends at $%04X, not $94EA: change DUP4 in cfg/nesos.cfg" % (end or 0))
rom = bytearray(open(rom_path, 'rb').read())
H, B = 16, 0x4000
n = end - 0x8000
rom[H + 4 * B:H + 4 * B + n] = rom[H + 6 * B:H + 6 * B + n]
open(rom_path, 'wb').write(rom)
print("dupbank: bank 6 $8000-$%04X copied to bank 4" % (end - 1))
