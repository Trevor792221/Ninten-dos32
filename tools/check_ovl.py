#!/usr/bin/env python3
"""Check that bank 4's code (the OVL segment) uses nothing of bank 6's.

Code in bank 4 runs with bank 4 at $8000 (src/banks.s), so it can use bank
7's routines and data, its own, and what bank 4 has a copy of (bank 6's
FONT and RODATA, and NMI6), but none of the rest of bank 6: an address
there is something else in bank 4.  This reads the source the way ca65
does (main.s and its includes, with the segment each line is in) and looks
up every name an OVL line uses in ld65's debug file, which says which
segment each label is in (bank 4's addresses are bank 6's too).

    python3 tools/check_ovl.py build/nesos.dbg
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATHS = ['src', 'src/nesp', 'build/p2', 'build', '.']


def find(name):
    for d in PATHS:
        p = os.path.join(ROOT, d, name)
        if os.path.exists(p):
            return p
    raise SystemExit('check_ovl: no ' + name)


def walk(path, state, out):
    for n, line in enumerate(open(path), 1):
        code = line.split(';')[0]
        m = re.match(r'\s*\.include\s+"([^"]+)"', code)
        if m:
            walk(find(m.group(1)), state, out)
            continue
        m = re.match(r'\s*\.segment\s+"(\w+)"', code)
        if m:
            state[0] = m.group(1)
            continue
        if state[0] == 'OVL' and code.strip():
            out.append((os.path.relpath(path, ROOT), n, code))


def main():
    segs, syms = {}, {}
    for line in open(sys.argv[1]):
        kind, _, rest = line.rstrip('\n').partition('\t')
        f = dict(x.split('=', 1) for x in rest.split(',') if '=' in x)
        if kind == 'seg':
            segs[f['id']] = f['name'].strip('"')
        elif kind == 'sym' and f.get('type') == 'lab' and 'seg' in f:
            syms.setdefault(f['name'].strip('"'), (segs.get(f['seg']), f['seg'], int(f['val'], 16)))
    syms = {n: (segs[i], v) for n, (_, i, v) in syms.items()}
    # bank 6's segments that bank 4 has no copy of (cfg/nesos.cfg's PRG0:
    # FONT, RODATA and NMI6 it has)
    bank6_only = {'SHELL', 'SHELL2'}
    lines = []
    walk(find('main.s'), ['CODE'], lines)
    bad = 0
    for f, n, code in lines:
        m = re.match(r'\s*(?:[@\w]+:)?\s*([a-z]{3})\s+(.*)', code)
        if not m:
            continue
        for name in re.findall(r'(?<![@\w$%\'])([A-Za-z_]\w*)', m.group(2)):
            if name not in syms:
                continue
            sg, a = syms[name]
            if sg not in bank6_only:
                continue
            print('%s:%d: %s is $%04X in %s, bank 6 only: %s' % (f, n, name, a, sg, code.strip()))
            bad += 1
    print('check_ovl: %d lines of bank 4 code, %d use bank 6' % (len(lines), bad))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
