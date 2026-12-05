#!/usr/bin/env python3
"""D:\\, the card in XS-1 (src/drive_d.s), on py65 against a model of XS-1.

The model is xs_test.py's, with the file commands of the spec
(hardware/external-storage/README.md, section 6) on a card held in a dict:
DIR, STAT, OPEN, READ, WRITE, CLOSE, CREATE, DELETE, RENAME, SETDATE.  Each
test puts a command line in linebuf, runs d_command (bank 4) the way
d_check does, and looks at the screen, the card, and C:\\ (its directory,
FAT and blocks in WRAM, as fs.s keeps them).
"""
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import xs_test  # noqa: E402
from xs_test import XS1, Console, down_halves, labels, PROFILES  # noqa: E402
from mmc1_boot import ROM  # noqa: E402

INC = open(os.path.join(os.path.dirname(ROM), '..', 'src', 'nesos.inc')).read()


def const(name):
    return int(re.search(r'^%s\s*=\s*(\$[0-9A-F]+|\d+)' % name, INC, re.M).group(1)
               .replace('$', '0x'), 0)


XSW = const('SCRIPTBUF') + const('SCRIPTMAX')
FILEBUF = 0x0400
DV = FILEBUF + 0x300
D_OP, D_RUN = DV, DV + 1
AP = 0x46
FSIZE = 0x4B
FS_DIR, FS_FAT, FS_DATA = 0x6410, 0x6510, 0x6600
NET = 0x6590
DATE_YEAR = NET + 10
CLK_SEC = 0x23
SCREEN = 0x6000
OPS = {'dir': 0, 'type': 1, 'cp': 2, 'del': 3, 'ren': 4, 'run': 5}


def n11(name):
    base, _, ext = name.upper().partition('.')
    return base.ljust(8).encode() + ext.ljust(3).encode()


class Card(XS1):
    """XS-1 with a card: files by 11-byte name."""

    def __init__(self, bus):
        super().__init__(bus)
        self.files = {}
        self.handles = {}
        self.card = True
        self.free_kb = 1234
        self.date = None
        self.cmds = []

    def answer(self, seq, p):
        cmd = p[0]
        self.cmds.append(cmd)
        if cmd < 0x02 or cmd > 0x0B:
            rep = super().answer(seq, p)
            if cmd == 0x01:
                # HELLO: card flag and free KB (XS-1's reply, section 6)
                data = bytearray([0, 1, 0, 3, 1 if self.card else 0])
                data += self.free_kb.to_bytes(3, 'little')
                data += bytes([0])
                self.prof = PROFILES[0]
                return down_halves(PROFILES[0], seq, bytes(data))
            return rep
        st, data = self.files_cmd(cmd, bytes(p[1:]))
        return down_halves(self.prof, seq, bytes([st]) + data)

    def files_cmd(self, cmd, a):
        if not self.card:
            return 1, b''
        if cmd == 0x02:                                     # DIR
            first = a[0] | a[1] << 8
            names = sorted(self.files)[first:first + 32]
            return 0, b''.join(n + len(self.files[n]).to_bytes(3, 'little') + b'\0'
                               for n in names)
        if cmd == 0x03:                                     # STAT
            f = self.files.get(a[:11])
            if f is None:
                return 2, b''
            return 0, len(f).to_bytes(3, 'little') + b'\0\0\0'
        if cmd == 0x04:                                     # OPEN
            name = a[1:12]
            if name not in self.files:
                return 2, b''
            h = min(set(range(4)) - set(self.handles))
            self.handles[h] = name
            return 0, bytes([h]) + len(self.files[name]).to_bytes(3, 'little')
        if cmd == 0x05:                                     # READ
            f = self.files[self.handles[a[0]]]
            off = int.from_bytes(a[1:4], 'little')
            n = a[4] | a[5] << 8
            return 0, bytes(f[off:off + n])
        if cmd == 0x06:                                     # WRITE
            f = self.files[self.handles[a[0]]]
            off = int.from_bytes(a[1:4], 'little')
            data = a[4:]
            if len(f) < off + len(data):
                f.extend(bytes(off + len(data) - len(f)))
            f[off:off + len(data)] = data
            return 0, len(f).to_bytes(3, 'little')
        if cmd == 0x07:                                     # CLOSE
            if a[0] not in self.handles:
                return 5, b''
            del self.handles[a[0]]
            return 0, b''
        if cmd == 0x08:                                     # CREATE
            size = int.from_bytes(a[:3], 'little')
            name = a[3:14]
            if name in self.files:
                return 3, b''
            self.files[name] = bytearray(size)
            h = min(set(range(4)) - set(self.handles))
            self.handles[h] = name
            return 0, bytes([h])
        if cmd == 0x09:                                     # DELETE
            if a[:11] not in self.files:
                return 2, b''
            del self.files[a[:11]]
            return 0, b''
        if cmd == 0x0A:                                     # RENAME
            old, new = a[:11], a[11:22]
            if old not in self.files:
                return 2, b''
            if new in self.files:
                return 3, b''
            self.files[new] = self.files.pop(old)
            return 0, b''
        if cmd == 0x0B:                                     # SETDATE
            self.date = a[:4]
            return 0, b''
        return 7, b''


class Machine(Console):
    def __init__(self):
        lbl = labels()
        lbl.update({'xs_B': XSW + 2, 'xs_un0': XSW + 6, 'xs_seq': XSW + 1,
                    'xc_again': XSW + 14, 'tout': 0xE8})
        super().__init__(open(ROM, 'rb').read()[16:], lbl)
        self.card = self.bus.xs = Card(self.bus)
        self.call('fs_format')
        self.call('term_clear')

    def screen(self):
        rows = []
        for r in range(4, 22):
            b = self.r(SCREEN + r * 32 + 1, 30)
            rows.append(''.join(chr(x & 0x7F) if 32 <= (x & 0x7F) < 127 else '#'
                                for x in b).rstrip())
        return [r for r in rows if r]

    def cmd(self, line):
        """Run a line's D:\\ command as d_check does: its words after the
        command's own, D_OP, then d_command."""
        self.call('term_clear')
        word, _, rest = line.partition(' ')
        lb = self.lbl['linebuf']
        text = line.encode() + b'\0'
        self.w(lb, *text)
        self.bus[AP] = len(word) + 1 if rest else len(word)
        self.bus[D_OP] = OPS[word]
        self.call('d_command')
        return self.screen()

    # C:\, as fs.s keeps it
    def c_put(self, name, data):
        self.w(FILEBUF, *data)
        self.bus[FSIZE], self.bus[FSIZE + 1] = len(data) & 0xFF, len(data) >> 8
        wb = self.lbl['wordbuf']
        self.w(wb, *(name.encode().ljust(9, b'\0')))
        assert self.call('fs_save')

    def c_files(self):
        out = {}
        for i in range(16):
            e = self.r(FS_DIR + i * 16, 16)
            if e[0] == 0:
                continue
            name = e[:8].rstrip(b'\0').decode()
            blk, size = e[8], e[9] | e[10] << 8
            data = b''
            while blk < 36 and len(data) < size:
                data += self.r(FS_DATA + blk * 128, 128)
                blk = self.bus[FS_FAT + blk]
            out[name] = data[:size]
        return out

    def c_free(self):
        return sum(1 for i in range(36) if self.bus[FS_FAT + i] == 0xFE)


def text(n, seed=0):
    return bytes((32 + (i * 7 + seed) % 90) if i % 40 != 39 else 10 for i in range(n))


class DriveD(unittest.TestCase):
    def test_dir(self):
        m = Machine()
        m.card.files[n11('readme.txt')] = bytearray(text(700))
        m.card.files[n11('game.nxe')] = bytearray(300)
        m.card.files[n11('notes')] = bytearray(5)
        out = m.cmd('dir d:\\')
        self.assertEqual(out[0], 'GAME.NXE        300')
        self.assertEqual(out[1], 'NOTES             5')
        self.assertEqual(out[2], 'README.TXT      700')
        self.assertEqual(out[3], '3 file(s), 1234 KB free')
        self.assertEqual(m.card.cmds[:2], [0x01, 0x02])

    def test_dir_more_than_one_reply(self):
        m = Machine()
        for i in range(40):
            m.card.files[n11('f%02d.txt' % i)] = bytearray(i)
        out = m.cmd('dir d:\\')
        self.assertEqual(out[-1], '40 file(s), 1234 KB free')
        self.assertEqual(m.card.cmds.count(0x02), 2)

    def test_type_finds_txt(self):
        m = Machine()
        body = text(600) + b'\x01\x02 the end\r\n'
        m.card.files[n11('readme.txt')] = bytearray(body)
        out = m.cmd('type d:\\readme')
        self.assertEqual(out[-1], '.. the end')         # CR left out, the rest as dots
        self.assertEqual(m.card.cmds.count(0x05), 3)       # 512 + 120 + none left
        self.assertEqual(m.card.handles, {})              # closed

    def test_copy_to_c(self):
        m = Machine()
        data = bytes((i * 13 + 5) & 0xFF for i in range(700))
        m.card.files[n11('game.nxe')] = bytearray(data)
        free = m.c_free()
        out = m.cmd('cp d:\\game')
        self.assertEqual(out, ['copied'])
        self.assertEqual(m.c_files()['game'], data)
        self.assertEqual(m.c_free(), free - 6)
        self.assertEqual(m.card.handles, {})

    def test_copy_to_c_other_name_replaces(self):
        m = Machine()
        m.c_put('prog', b'old' * 100)
        data = bytes(range(256)) * 2 + b'xyz'
        m.card.files[n11('game.nxe')] = bytearray(data)
        out = m.cmd('cp D:\\GAME.NXE prog')
        self.assertEqual(out, ['copied'])
        self.assertEqual(m.c_files(), {'prog': data})
        self.assertEqual(m.c_free(), 36 - 5)

    def test_copy_to_c_full_leaves_it_alone(self):
        m = Machine()
        m.c_put('keep', b'k' * 1000)
        for i in range(3):
            m.c_put('f%d' % i, bytes(1000))
        before, free = m.c_files(), m.c_free()
        m.card.files[n11('big.txt')] = bytearray(text(free * 128 + 1))
        out = m.cmd('cp d:\\big')
        self.assertEqual(out, ['C:\\ is full (df)'])
        self.assertEqual((m.c_files(), m.c_free()), (before, free))

    def test_copy_to_c_lost_reply(self):
        m = Machine()
        data = text(1000, 3)
        m.card.files[n11('a.txt')] = bytearray(data)
        seen = []
        orig = m.card.answer

        def answer(seq, p):
            if p[0] == 0x05 and not seen:
                seen.append(1)
                m.card.drop = 1                            # the first READ's reply lost
            return orig(seq, p)
        m.card.drop = 0
        m.card.answer = answer
        out = m.cmd('cp d:\\a')
        self.assertEqual(out, ['copied'])
        self.assertEqual(m.c_files()['a'], data)

    def test_copy_from_c(self):
        m = Machine()
        data = text(1000, 1)
        m.c_put('notes', data)
        out = m.cmd('cp notes d:\\')
        self.assertEqual(out, ['copied to D:\\NOTES.TXT'])
        self.assertEqual(bytes(m.card.files[n11('notes.txt')]), data)
        self.assertEqual(m.card.cmds.count(0x06), 2)       # 512 + 488
        self.assertEqual(m.card.handles, {})

    def test_copy_program_from_c_replaces(self):
        m = Machine()
        prog = b'NX\x01' + bytes(range(200))
        m.c_put('spin', prog)
        m.card.files[n11('spin.nxe')] = bytearray(b'old')
        out = m.cmd('cp spin d:')
        self.assertEqual(out, ['copied to D:\\SPIN.NXE'])
        self.assertEqual(bytes(m.card.files[n11('spin.nxe')]), prog)

    def test_copy_from_c_named(self):
        m = Machine()
        m.c_put('a', b'abc')
        out = m.cmd('cp a d:\\b.dat')
        self.assertEqual(out, ['copied to D:\\B.DAT'])
        self.assertEqual(bytes(m.card.files[n11('b.dat')]), b'abc')

    def test_del_and_ren(self):
        m = Machine()
        m.card.files[n11('old.txt')] = bytearray(b'1')
        m.card.files[n11('gone.nxe')] = bytearray(b'2')
        self.assertEqual(m.cmd('ren d:\\old new'), ['renamed'])
        self.assertEqual(m.cmd('del d:\\gone'), ['deleted'])
        self.assertEqual(sorted(m.card.files), [n11('new.txt')])

    def test_not_found(self):
        m = Machine()
        self.assertEqual(m.cmd('type d:\\nothing'), ['D:\\: file not found'])
        self.assertEqual(m.card.cmds.count(0x03), 3)       # NAME, NAME.NXE, NAME.TXT

    def test_run(self):
        m = Machine()
        prog = b'NX\x01' + bytes(range(100))
        m.card.files[n11('spin.nxe')] = bytearray(prog)
        m.card.files[n11('spin')] = bytearray(b'not this')
        m.cmd('run d:\\spin')
        self.assertEqual(m.bus[D_RUN], 1)
        self.assertEqual(m.r(FILEBUF, len(prog)), prog)
        self.assertEqual(m.bus[FSIZE] | m.bus[FSIZE + 1] << 8, len(prog))
        self.assertEqual(m.r(m.lbl['wordbuf'], 5), b'spin\0')

    def test_run_too_big(self):
        m = Machine()
        m.card.files[n11('big.nxe')] = bytearray(600)
        out = m.cmd('run d:\\big')
        self.assertEqual(out, ['too big to run from D:\\: cp it', 'to C:\\ and run it there'])
        self.assertEqual(m.bus[D_RUN], 0)

    def test_no_card_no_xs1(self):
        m = Machine()
        m.card.card = False
        self.assertEqual(m.cmd('dir d:\\'), ['D:\\ has no card'])
        m = Machine()
        m.card.drop = 99
        self.assertEqual(m.cmd('dir d:\\'), ['no XS-1: no answer on LOAD'])

    def test_setdate(self):
        m = Machine()
        m.w(DATE_YEAR, 2026 & 0xFF, 2026 >> 8, 12, 4)
        m.w(CLK_SEC, 30, 45, 13)
        m.cmd('dir d:\\')
        date = ((2026 - 1980) << 9) | (12 << 5) | 4
        time = (13 << 11) | (45 << 5) | 15
        self.assertEqual(bytes(m.card.date), bytes([date & 255, date >> 8, time & 255, time >> 8]))


if __name__ == '__main__':
    unittest.main(verbosity=2)
