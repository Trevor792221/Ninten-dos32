#!/usr/bin/env python3
"""Folders, as in cmd: cd, dir, tree, type, and the prompt (src/nav.s).

Run in the cynes emulator through the shell, as a person would use it.
"""
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from harness import Sim, ROOT, NES_INPUT_A, NES_INPUT_B, NES_INPUT_DOWN, NES_INPUT_UP  # noqa: E402

SIZES = os.path.join(ROOT, 'build', 'p2', 'romfiles.inc')


def sizes():
    out = {}
    for line in open(SIZES).read().splitlines():
        m = re.match(r'SZ_(\w+) = (\d+)', line)
        if m:
            out[m.group(1)] = int(m.group(2))
    return out


class Folders(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.s = Sim()
        cls.s.run('echo hello > notes', fast=True)

    def run_(self, cmd, settle=40):
        return self.s.run(cmd, settle=settle, fast=True)

    def setUp(self):
        self.run_('cd \\')

    def prompt(self):
        return [l for l in self.s.terminal() if l][-1]

    def test_prompt_and_cd(self):
        self.assertEqual(self.prompt(), 'C:\\>')
        self.assertEqual(self.run_('cd')[0], 'C:\\')
        self.run_('cd system')
        self.assertEqual(self.prompt(), 'C:\\SYSTEM>')
        self.assertEqual(self.run_('cd')[0], 'C:\\SYSTEM')
        self.run_('cd ..')
        self.assertEqual(self.prompt(), 'C:\\>')
        self.run_('cd C:\\BIN')
        self.assertEqual(self.prompt(), 'C:\\BIN>')
        self.run_('cd..')
        self.assertEqual(self.prompt(), 'C:\\>')
        self.run_('cd\\diag')
        self.assertEqual(self.prompt(), 'C:\\DIAG>')
        self.run_('cd \\')
        self.run_('cd Apps\\')
        self.assertEqual(self.prompt(), 'C:\\APPS>')
        self.assertEqual(self.run_('cd system')[0], 'path not found')   # one level
        self.assertEqual(self.prompt(), 'C:\\APPS>')
        self.assertEqual(self.run_('cd \\nowhere')[0], 'path not found')
        self.run_('cd \\.')
        self.assertEqual(self.prompt(), 'C:\\>')

    def test_dir_root(self):
        out = self.run_('dir')
        self.assertEqual(out[0], ' Directory of C:\\')
        for line, name in zip(out[2:7], ('SYSTEM', 'BIN', 'APPS', 'DIAG', 'ROM')):
            self.assertRegex(line, r'^%s +<DIR>$' % name)
            self.assertEqual(len(line), 26)
        self.assertRegex(out[7], r'^notes +6$')
        self.assertEqual(len(out[7]), 26)
        self.assertRegex(out[8], r'^  1 File\(s\)\s+6 bytes$')
        self.assertRegex(out[9], r'^  5 Dir\(s\)\s+\d+ bytes free$')

    def test_dir_system_sizes(self):
        sz = sizes()
        self.run_('cd system')
        self.s.kbd('dir\n')                 # 22 lines: the top 4 scroll away
        term = [l for l in self.s.terminal() if l]
        names = ['KERNEL', 'POST', 'BOOT', 'BIOS', 'VIDEO', 'CONSOLE', 'KEYBOARD',
                 'FAMIKEY', 'NESP32', 'FS', 'TAPE', 'SHELL', 'VIEWER', 'LOADER', 'CLOCK',
                 'FONT', 'STRINGS']
        files = term[-18:-3]
        self.assertEqual(len(files), 15)
        for line, name in zip(files, names[2:]):
            got = line.split()
            self.assertEqual(got[0], name)
            self.assertRegex(got[2], r'^[0-7]:[0-9A-F]{4}$')
            self.assertEqual(int(got[3]), sz[name], line)
        total = sum(sz[n] for n in names)
        self.assertRegex(term[-3], r'^ 17 File\(s\)\s+%d bytes$' % total)
        self.assertEqual(sz['FONT'], 4096)
        self.assertEqual(files[-2].split()[2], '6:8000', 'the font is the start of bank 6')

    def test_type(self):
        self.run_('cd system')
        out = self.run_('type nesp32.sys')
        self.assertEqual(out[:3], ['the nesp32 link on port 2:', 'the network clock, its setup', 'and a Bluetooth keyboard'])
        self.assertRegex(out[3], r'^in the ROM at:$')
        self.assertRegex(out[4], r'^[0-7]:[0-9A-F]{4}-[0-9A-F]{4} [0-7]:[0-9A-F]{4}-[0-9A-F]{4}$')
        self.assertTrue(any(re.search(r'\b3:[0-9A-F]{4}-', l) for l in out[4:7]), out)   # the setup, in bank 3
        self.assertTrue(any('7:FE00-FF' in l for l in out[4:8]), out)   # the serial routines
        self.assertTrue(any(re.match(r'^size \d+ bytes$', l) for l in out[5:10]), out)
        self.assertEqual(self.run_('cat font.chr')[:3], ['the 8x8 font, put in CHR-RAM', 'at power-on',
                                                         'in the ROM at: 6:8000-8FFF'])
        self.assertEqual(self.run_('type nope.sys')[0], 'file not found')
        self.run_('cd \\bin')
        out = self.run_('type ls.com')
        self.assertEqual(out[:2], ['ls', 'list files and free space'])
        self.assertRegex(out[2], r'^starts at 6:[89AB][0-9A-F]{3}$')
        self.assertEqual(self.run_('type cd.com')[0], 'cd [PATH]')
        self.run_('cd \\rom')
        self.assertEqual(self.run_('type bank7.bin')[2], 'in the ROM at: 7:C000-FFFF')
        self.run_('cd \\')
        self.assertEqual(self.run_('type notes')[0], 'hello', 'C:\\ is the disk')

    def test_bin_wide(self):
        self.run_('cd bin')
        self.s.kbd('dir /w\n', settle=60)          # 23 lines: the top scrolls away
        term = [l for l in self.s.terminal() if l]
        joined = ' '.join(term)
        for name in ('TLOAD.COM', 'DIAG.COM', 'CD.COM', 'DATE.COM', 'TREE.COM', 'VIEW.COM'):
            self.assertIn(name, joined)
        self.assertRegex(term[-3], r'^ 47 File\(s\)\s+0 bytes$')
        self.assertRegex(term[-2], r'^\s+0 Dir\(s\)')

    def test_read_only(self):
        self.run_('cd system')
        self.assertEqual(self.run_('new x')[:2], ['access denied:', 'C:\\SYSTEM is read-only'])
        self.assertEqual(self.run_('echo hi > x')[0], 'access denied:')
        self.assertEqual(self.run_('rm kernel.sys')[0], 'access denied:')
        self.assertEqual(self.run_('basic notes')[0], 'access denied:')
        self.assertEqual(self.run_('echo hi')[0], 'hi')
        self.assertEqual(self.run_('calc 6*7')[0], '= 42')
        self.run_('cd \\')
        self.assertEqual(self.run_('ls')[0], 'notes     6', "ls in C:\\ is v1.7's")

    def test_apps(self):
        self.run_('cd apps')
        out = self.run_('dir')
        self.assertRegex(out[2], r'^BASIC    EXE 7:DB42 +3059$')
        self.assertRegex(out[3], r'^  1 File\(s\)')

    def test_tree(self):
        out = self.run_('tree')
        self.assertEqual(out[:6], ['C:\\', '+---SYSTEM', '+---BIN', '+---APPS', '+---DIAG',
                                   '\\---ROM'])
        self.run_('cd diag')
        self.assertEqual(self.run_('tree /f')[:2], ['C:\\DIAG', '    NESDIAG.NES'])
        self.assertEqual(self.run_('tree')[1], 'no subfolders')

    def test_help(self):
        out = self.run_('help')
        self.assertIn('dirs:  cd dir tree view date', out)
        self.assertEqual(self.run_('help view')[0], 'view FILE  or  view ADDRESS')
        self.assertEqual(self.run_('help cd')[0], 'cd [PATH]')
        self.assertEqual(self.run_('help dir')[0], 'dir [/w]')
        self.assertEqual(self.run_('help tree')[0], 'tree [/f]')
        self.assertEqual(self.run_('help new')[0], 'new FILE')
        self.assertEqual(self.run_('help wait')[0][:4], 'wait')
        self.assertEqual(self.run_('help frob')[0], 'no such command')
        self.assertIn('setup: nesp32 (wi-fi, keys)', out)
        self.assertEqual(self.run_('help nesp32')[:2], ['nesp32', 'set up the nesp32: join a'])

    def test_nesp32_setup(self):
        # bank 4's code, on the emulator's MMC1, with no nesp32 on port 2
        self.s.enter('nesp32', settle=300)
        term = self.s.terminal()
        self.assertEqual(term[0], 'NESP32 SETUP')
        self.assertEqual(term[2], 'no nesp32 answers')
        self.assertEqual(term[8], '> join a network')
        self.s.press(NES_INPUT_DOWN)
        self.s.settle(20)
        self.assertEqual(self.s.terminal()[9], '> join one by its name')
        self.s.press(NES_INPUT_B)
        self.s.settle(60)
        self.assertIn('2  clock  sleep', self.run_('ps'))      # bank 6 back, the clock still running
        self.assertTrue(any('5 Dir(s)' in l for l in self.run_('dir \\')))

    def test_line_fits_after_prompt(self):
        self.run_('cd system')
        self.s.kbd('echo ' + 'x' * 30 + '\n')
        term = self.s.terminal()
        line = [l for l in term if l.startswith('C:\\SYSTEM>echo')][-1]
        self.assertEqual(len(line), 29, 'the line stops where the screen does')


class View(unittest.TestCase):
    """view: the ROM's own bytes, as hex and as 6502 assembly"""

    @classmethod
    def setUpClass(cls):
        cls.s = Sim()
        cls.rom = open(os.path.join(ROOT, 'build', 'nesos.nes'), 'rb').read()[16:]

    def open(self, cmd):
        self.s.kbd(cmd + '\n', settle=120)
        return self.s.terminal()

    def key(self, button, settle=90):
        self.s.press(button)
        self.s.settle(settle)
        return self.s.terminal()

    def tearDown(self):
        self.key(NES_INPUT_B, 30)

    def rom_bytes(self, bank, addr, n):
        off = bank * 0x4000 + (addr & 0x3FFF)
        return self.rom[off:off + n]

    def test_hex_is_the_rom(self):
        term = self.open('view 7:C000')
        self.assertEqual(term[0], 'BANK7.BIN    HEX 0000/4000')
        self.assertEqual(term[17], 'A:hex/asm UD LR:move B:done')
        for row in range(1, 17):
            addr = 0xC000 + (row - 1) * 7
            want = ' '.join('%02X' % b for b in self.rom_bytes(7, addr, 7))
            self.assertEqual(term[row], '7:%04X %s' % (addr, want))

    def test_other_banks(self):
        for bank in (0, 2, 5):
            term = self.open('view %d:8000' % bank)
            want = ' '.join('%02X' % b for b in self.rom_bytes(bank, 0x8000, 7))
            self.assertEqual(term[1], '%d:8000 %s' % (bank, want))
            self.key(NES_INPUT_B, 30)
        term = [l for l in self.s.terminal() if l]
        self.assertEqual(term[-1], 'C:\\>', 'B ends, and the shell carries on')

    def test_assembly(self):
        self.open('view 7:FFFA')                     # the vectors: not code
        term = self.key(NES_INPUT_A)
        self.assertTrue(term[0].startswith('BANK7.BIN    ASM 3FFA/4000'))
        self.key(NES_INPUT_B, 30)
        self.open('view 7:C000')                     # reset: bank 6's stub's target
        term = self.key(NES_INPUT_A)
        self.assertEqual(term[1], '7:C000 A9 00    LDA #$00')
        self.assertEqual(term[2], '7:C002 85 00    STA $00')
        term = self.key(NES_INPUT_DOWN)
        self.assertEqual(term[1], '7:C002 85 00    STA $00')
        term = self.key(NES_INPUT_UP)
        self.assertEqual(term[1], '7:C000 A9 00    LDA #$00')

    def test_file_runs_through_its_extents(self):
        self.s.kbd('cd system\n')
        term = self.open('view kernel.sys')
        self.assertEqual(term[0][:17], 'KERNEL.SYS   HEX ')
        self.assertTrue(term[1].startswith('7:C5'), term[1])
        self.s.kbd('cd \\\n')

    def test_command(self):
        self.s.kbd('cd bin\n')
        term = self.open('view ls.com')
        self.assertTrue(term[0].startswith('BANK6.BIN'), term)
        self.assertTrue(term[1].startswith('6:'))
        self.s.kbd('cd \\\n')

    def test_ram(self):
        term = self.open('view $6400')               # the disk's header
        self.assertEqual(term[0], 'WRAM         HEX 0400/2000')
        self.assertTrue(term[1].startswith('-:6400 4E 4F 53 46 53'), term[1])   # NOSFS

    def test_errors(self):
        self.key(NES_INPUT_B, 10)
        for cmd, want in (('view 6:C000', 'not in that bank'), ('view $3000', 'no such address'),
                          ('view 8:8000', 'no such address'), ('view nothing', 'file not found')):
            self.assertEqual(self.s.run(cmd, fast=True)[0], want)


if __name__ == '__main__':
    unittest.main(verbosity=2)
