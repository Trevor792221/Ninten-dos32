#!/usr/bin/env python3
"""Folders, as in cmd: cd, dir, tree, type, and the prompt (src/nav.s).

Run in the cynes emulator through the shell, as a person would use it.
"""
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from harness import Sim, ROOT  # noqa: E402

SIZES = os.path.join(ROOT, 'build', 'p2', 'sizes.inc')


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
        self.assertEqual(out[:7], [' Directory of C:\\', '',
                                   'SYSTEM         <DIR>', 'BIN            <DIR>',
                                   'APPS           <DIR>', 'DIAG           <DIR>',
                                   'notes              6'])
        self.assertRegex(out[7], r'^  1 File\(s\)\s+6 bytes$')
        self.assertRegex(out[8], r'^  4 Dir\(s\)\s+\d+ bytes free$')

    def test_dir_system_sizes(self):
        sz = sizes()
        self.run_('cd system')
        self.s.kbd('dir\n')                 # 21 lines: the top 3 scroll away
        term = [l for l in self.s.terminal() if l]
        names = ['KERNEL', 'POST', 'BOOT', 'BIOS', 'VIDEO', 'CONSOLE', 'KEYBOARD',
                 'FAMIKEY', 'NESP32', 'FS', 'TAPE', 'SHELL', 'CLOCK', 'FONT', 'STRINGS']
        files = term[-18:-3]
        self.assertEqual(len(files), 15)
        for line, name in zip(files, names):
            got = line.split()
            self.assertEqual(got[0], name)
            self.assertEqual(int(got[2]), sz[name], line)
        total = sum(sz[n] for n in names)
        self.assertRegex(term[-3], r'^ 15 File\(s\)\s+%d bytes$' % total)
        self.assertRegex(term[-2], r'^  0 Dir\(s\)\s+\d+ bytes free$')
        self.assertEqual(sz['FONT'], 4096)

    def test_type(self):
        sz = sizes()
        self.run_('cd system')
        out = self.run_('type nesp32.sys')
        self.assertEqual(out[:3], ['the nesp32 link on port 2 and', 'the network clock',
                                   'size %d bytes of ROM' % sz['NESP32']])
        self.assertEqual(self.run_('cat KERNEL')[0], 'tasks, the scheduler, the NMI,')
        self.assertEqual(self.run_('type nope.sys')[0], 'file not found')
        self.run_('cd \\bin')
        self.assertEqual(self.run_('type ls.com')[:2], ['ls', 'list files and free space'])
        self.assertEqual(self.run_('type cd.com')[0], 'cd [PATH]')
        self.run_('cd \\')
        self.assertEqual(self.run_('type notes')[0], 'hello', 'C:\\ is the disk')

    def test_bin_wide(self):
        self.run_('cd bin')
        self.s.kbd('dir /w\n', settle=60)          # 23 lines: the top scrolls away
        term = [l for l in self.s.terminal() if l]
        joined = ' '.join(term)
        for name in ('TLOAD.COM', 'DIAG.COM', 'CD.COM', 'DATE.COM', 'TREE.COM'):
            self.assertIn(name, joined)
        self.assertRegex(term[-3], r'^ 46 File\(s\)\s+0 bytes$')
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

    def test_run_by_name(self):
        self.run_('cd apps')
        self.assertEqual(self.run_('count')[0], 'started as task 3')
        self.run_('kill 3')
        self.run_('cd \\')
        self.assertEqual(self.run_('count')[0], 'unknown command: count')

    def test_tree(self):
        out = self.run_('tree')
        self.assertEqual(out[:5], ['C:\\', '+---SYSTEM', '+---BIN', '+---APPS', '\\---DIAG'])
        self.run_('cd diag')
        self.assertEqual(self.run_('tree /f')[:2], ['C:\\DIAG', '    NESDIAG.NES'])
        self.assertEqual(self.run_('tree')[1], 'no subfolders')

    def test_help(self):
        out = self.run_('help')
        self.assertIn('dirs:  cd dir tree date', out)
        self.assertEqual(self.run_('help cd')[0], 'cd [PATH]')
        self.assertEqual(self.run_('help dir')[0], 'dir [/w]')
        self.assertEqual(self.run_('help tree')[0], 'tree [/f]')
        self.assertEqual(self.run_('help new')[0], 'new FILE')
        self.assertEqual(self.run_('help wait')[0][:4], 'wait')
        self.assertEqual(self.run_('help frob')[0], 'no such command')

    def test_line_fits_after_prompt(self):
        self.run_('cd system')
        self.s.kbd('echo ' + 'x' * 30 + '\n')
        term = self.s.terminal()
        line = [l for l in term if l.startswith('C:\\SYSTEM>echo')][-1]
        self.assertEqual(len(line), 29, 'the line stops where the screen does')


if __name__ == '__main__':
    unittest.main(verbosity=2)
