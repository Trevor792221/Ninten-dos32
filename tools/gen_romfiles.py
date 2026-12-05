#!/usr/bin/env python3
"""Where the files of C:\\SYSTEM, C:\\APPS and C:\\DIAG really are in the ROM.

    python3 tools/gen_romfiles.py --zero OUT.inc
    python3 tools/gen_romfiles.py DBG LBL OUT.inc
    python3 tools/gen_romfiles.py DBG LBL --check ROMFILES.inc

Each of those files is a part of the OS, and is made of the ROM's own bytes:
one or more address ranges ("extents") in the banks. They are worked out
from ld65's debug file, which says which source line made every byte: each
module's code is a run of addresses in its segment (bytes a macro from
another file put inside it stay with it), and every run is put with the OS
file its source belongs to. A file's size is the sum of its extents; its biggest extent is listed
first, as where the file is (dir shows that address).

OUT.inc has SZ_<NAME> (the size) and, in segment FARGEN (the end of bank 5),
ext_<NAME>: a count, then (bank, address, length) for each extent. The build
assembles twice: first with every file empty (--zero), then with what the
first build gives. FARGEN is the last thing in bank 5 and is not part of any
file, so the second build's layout is the first's, and --check proves the
second build gives the same extents again.
"""
import collections
import re
import sys

# OS file -> source files whose code it is
FILES = {
    'KERNEL':   ['src/kernel.s', 'src/ext.s', 'src/banks.s', 'src/main.s', 'src/nesos.inc'],
    'POST':     ['src/post.s', 'src/memsize.s'],
    'BOOT':     ['src/boot.s'],
    'BIOS':     ['src/bios.s', 'src/bios2.s'],
    'VIDEO':    ['src/video.s'],
    'CONSOLE':  ['src/console.s'],
    'KEYBOARD': ['src/keyboard.s'],
    'FAMIKEY':  ['src/famikey.s'],
    'NESP32':   ['src/nesp.s', 'src/nesp/nesp.inc', 'build/link.inc', 'src/fetch_a.s',
                 'src/fetch_b.s', 'src/mailbox.s', 'src/mailbox_req.s',
                 'src/setup.s', 'src/btkbd.s'],
    'FS':       ['src/fs.s'],
    'TAPE':     ['src/tape.s', 'src/xs.s', 'src/drive_d.s'],
    'SHELL':    ['src/shell.s', 'src/commands.s', 'src/nav.s', 'src/fardata.s',
                 'src/install.s', 'src/install_more.s', 'src/install_data.s',
                 'src/install_msgs.s'],
    'LOADER':   ['src/prog.s', 'src/prog_load.s', 'src/run.s'],
    'VIEWER':   ['src/view.s', 'src/far.s', 'build/dis.inc'],
    'BASIC':    ['src/basic.s'],
    'NESDIAG':  ['src/diag.s'],
}
# programs.s, by label: each part runs from its label to the next one here
PROGRAMS = [('CLOCK', 'clock_task'), ('SHELL', 'widget_col_of')]
NAMES = sorted(set(FILES) | {n for n, _ in PROGRAMS} | {'FONT', 'STRINGS'})
IGNORE = ('src/header.s',)          # the iNES header is not in the ROM's banks
ABSORB = 64                         # a shorter run inside another file's is that file's
MAX_EXTENTS = 12


def records(path):
    out = collections.defaultdict(list)
    for line in open(path):
        kind, _, rest = line.rstrip('\n').partition('\t')
        out[kind].append({m.group(1): m.group(2).strip('"')
                          for m in re.finditer(r'(\w+)=("[^"]*"|[^,]+)', rest)})
    return out


def labels(path):
    out = {}
    for line in open(path):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out


def owners(dbg):
    """ROM offset -> (source file, CPU address, segment name)"""
    r = records(dbg)
    files = {int(f['id']): f['name'] for f in r['file']}
    segs = {int(s['id']): s for s in r['seg']}
    spans = {int(s['id']): s for s in r['span']}
    own = {}
    for line in r['line']:
        if line.get('type', '0') != '0' or 'span' not in line:
            continue
        for sid in line['span'].split('+'):
            sp = spans[int(sid)]
            seg = segs[int(sp['seg'])]
            if 'ooffs' not in seg:
                continue
            for i in range(int(sp['size'])):
                off = int(seg['ooffs']) + int(sp['start']) + i
                own.setdefault(off, (files[int(line['file'])],
                                     int(seg['start'], 16) + int(sp['start']) + i, seg['name']))
    return own


def os_name(src, addr, seg, marks):
    if src == 'src/data.s':
        return 'FONT' if seg == 'FONT' else 'STRINGS'
    if src == 'src/programs.s':
        name = 'SHELL'
        for start, n in marks:
            if addr >= start:
                name = n
        return name
    if re.match(r'build/p\d/romfiles\.inc$', src):
        return None                                 # FARGEN: the table itself
    for n, fs in FILES.items():
        if src in fs:
            return n
    raise SystemExit('no OS file for %s' % src)


def extents(dbg, lbl):
    own = owners(dbg)
    lab = labels(lbl)
    marks = sorted((lab[label], name) for name, label in PROGRAMS)
    # runs of one source file, in ROM order, within a segment
    runs = []
    for off in sorted(own):
        src, addr, seg = own[off]
        if src in IGNORE:
            continue
        r = runs[-1] if runs else None
        if r and r['src'] == src and r['seg'] == seg and r['end'] == off:
            r['end'] += 1
        else:
            runs.append({'src': src, 'seg': seg, 'start': off, 'end': off + 1, 'addr': addr})
    # a short run of another file between two runs of one file (a macro of
    # post.s inside kernel.s's reset, say) belongs to the one it is inside
    changed = True
    while changed:
        changed = False
        for i in range(1, len(runs) - 1):
            a, b, c = runs[i - 1], runs[i], runs[i + 1]
            if (a['src'] == c['src'] != b['src'] and a['seg'] == b['seg'] == c['seg']
                    and b['end'] - b['start'] < ABSORB and a['end'] == b['start']
                    and b['end'] == c['start']):
                a['end'] = c['end']
                del runs[i:i + 2]
                changed = True
                break
    # each run byte by byte to its OS file (programs.s splits by label), merged
    out = collections.defaultdict(list)
    for r in runs:
        for off in range(r['start'], r['end']):
            src, addr, seg = own[off]
            name = os_name(r['src'], addr, seg, marks)
            if name is None:
                continue
            bank = (off - 16) // 0x4000
            e = out[name]
            if e and e[-1][0] == bank and e[-1][1] + e[-1][2] == addr:
                e[-1][2] += 1
            else:
                e.append([bank, addr, 1])
    for name, e in out.items():
        assert len(e) <= MAX_EXTENTS, (name, len(e))
        # the biggest first (where the file "is"), then the rest in ROM order
        big = max(e, key=lambda x: x[2])
        e.remove(big)
        e.insert(0, big)
    return out


def write(path, ext):
    with open(path, 'w') as f:
        f.write('; Generated by tools/gen_romfiles.py. Do not edit.\n')
        for n in NAMES:
            f.write('SZ_%s = %d\n' % (n, sum(x[2] for x in ext.get(n, []))))
        f.write('\n.segment "FARGEN"\n')
        for n in NAMES:
            e = ext.get(n, [])
            f.write('ext_%s:\n    .byte %d\n' % (n, len(e)))
            for bank, addr, length in e:
                f.write('    .byte %d\n    .word $%04X, %d\n' % (bank, addr, length))


def read(path):
    text = open(path).read()
    return text


def main(argv):
    if argv[1] == '--zero':
        write(argv[2], {})
        return 0
    ext = extents(argv[1], argv[2])
    if argv[3] == '--check':
        import io
        import tempfile
        with tempfile.NamedTemporaryFile('r', suffix='.inc') as tmp:
            write(tmp.name, ext)
            got = open(tmp.name).read()
        if got != open(argv[4]).read():
            print('ROM files changed between the two passes')
            return 1
        total = sum(x[2] for e in ext.values() for x in e)
        print('OS files: %d bytes in %d files, %d extents, as built'
              % (total, len(ext), sum(len(e) for e in ext.values())))
        return 0
    write(argv[3], ext)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
