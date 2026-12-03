#!/usr/bin/env python3
"""Programs loaded from the disk (src/prog.s, prog_load.s, run.s), in the
cynes emulator through the shell.

The test programs in tests/programs/ are built here with tools/mknxe.py.
Each is written onto the emulated disk as fs_save would (Sim.put_file).
"""
import os
import subprocess
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from harness import Sim, ROOT  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(ROOT, 'build', 'test-programs')
WIDGET_ROW = 2


def build(name, fg=False):
    os.makedirs(OUT, exist_ok=True)
    out = os.path.join(OUT, name + '.nxe')
    cmd = [sys.executable, os.path.join(ROOT, 'tools', 'mknxe.py')] + (['--fg'] if fg else [])
    subprocess.run(cmd + [os.path.join(HERE, 'programs', name + '.s'), out],
                   check=True, stdout=subprocess.DEVNULL)
    return open(out, 'rb').read()


TICK, FOREVER, ASK = build('tick'), build('forever'), build('ask', fg=True)


def cell(s, task):
    """The status area cell of a user task (10 columns from 1, 11, 21)"""
    col = 1 + (task - 3) * 10
    return s.row(WIDGET_ROW)[col:col + 10]


class Programs(unittest.TestCase):
    def setUp(self):
        self.s = Sim()
        for name, data in (('tick', TICK), ('forever', FOREVER), ('ask', ASK)):
            self.s.put_file(name, data)

    def run_(self, cmd, settle=40):
        return self.s.run(cmd, settle=settle, fast=True)

    def test_listed(self):
        self.assertEqual(self.run_('run')[0], 'programs: tick forever ask')
        out = self.run_('dir')
        self.assertIn('tick     NXE            73', out)

    def test_three_at_once(self):
        for task in (3, 4, 5):
            self.assertEqual(self.run_('run forever')[0], 'started as task %d' % task)
        self.assertEqual(self.run_('run forever')[0], 'no free task slot')
        self.s.settle(20)
        for task, letter in ((3, 'A'), (4, 'B'), (5, 'C')):
            self.assertEqual(cell(self.s, task)[:2], '%d:' % task)
            self.assertEqual(cell(self.s, task)[3], letter, 'each in its own slot, relocated')
        ps = self.run_('ps')
        self.assertTrue(ps[4].startswith('3  forever'), ps)
        self.assertEqual(self.run_('kill 4')[0], 'killed')
        self.s.settle(5)
        self.assertEqual(cell(self.s, 4).strip(), '', 'kill clears its cell')
        self.assertEqual(self.run_('forever')[0], 'started as task 4', 'by name, in the freed slot')

    def test_exits_itself(self):
        self.assertEqual(self.run_('run tick', settle=20)[0], 'started as task 3')
        self.assertEqual(cell(self.s, 3)[:8], '3:tick 0')
        self.s.settle(200)
        ps = self.run_('ps')
        self.assertFalse(any(l.startswith('3 ') for l in ps), ps)
        self.assertEqual(cell(self.s, 3).strip(), '', 'its cell is cleared')

    def test_foreground(self):
        for _ in range(3):
            self.run_('run forever')               # every slot taken: no matter
        self.s.kbd('ask\n')
        self.s.kbd('21\n')
        term = [l for l in self.s.terminal() if l]
        self.assertEqual(term[-3:], ['n? 21', '42', 'C:\\>'])
        self.s.kbd('ask\n')
        self.s.kbd('x\n')                           # SYS_EXIT two calls deep
        term = [l for l in self.s.terminal() if l]
        self.assertEqual(term[-3:], ['n? x', 'bye', 'C:\\>'])
        self.assertEqual(self.run_('calc 6*7')[0], '= 42', 'the shell is fine after')

    def test_not_programs(self):
        self.run_('echo hello > notes')
        self.assertEqual(self.run_('run notes')[0], 'not a program')
        self.assertEqual(self.run_('notes')[0], 'not a program')
        self.assertEqual(self.run_('run nothing')[0], 'no such program')
        self.assertEqual(self.run_('nothing')[0], 'unknown command: nothing')
        big = bytearray(TICK)
        big[6], big[7] = 0xF1, 0x01                 # memory 497
        self.s.put_file('big', bytes(big))
        self.assertEqual(self.run_('run big')[0], 'too big for a slot')

    def test_install_needs_nesp32(self):
        out = self.run_('install spin', settle=200)
        self.assertTrue(out[0].startswith('downloading.'), out)
        self.assertEqual(out[1], 'no nesp32')
        self.run_('cd system')
        self.assertEqual(self.run_('install spin')[0], 'access denied:')

    def test_help(self):
        self.assertEqual(self.run_('help install')[:2], ['install NAME', 'get a program.'])
        self.assertEqual(self.run_('help run')[2], 'programs on the disk')
        self.assertIn('progs: run NAME  install NAME', self.run_('help'))


class Disk(unittest.TestCase):
    """v1.7's disk was 48 blocks; this one is 36 (the rest are slots)"""

    def boot_with(self, setup):
        s = Sim()
        s.run('echo kept > keep', fast=True)
        s.nes[0x640E] = 0                           # as if never checked
        for b in range(36, 48):                     # v1.7 kept blocks 36-47 free
            s.nes[0x6510 + b] = 0xFE
        setup(s)
        s.nes.reset()
        s.wait_boot()
        return s

    def test_v17_disk_kept(self):
        s = self.boot_with(lambda s: None)
        self.assertEqual(s.run('type keep', fast=True)[0], 'kept')

    def test_v17_disk_using_the_slots_is_formatted(self):
        def use_block_40(s):
            s.nes[0x6510 + 40] = 0xFF               # a file's block in a slot now
        s = self.boot_with(use_block_40)
        self.assertIn('disk formatted', s.terminal())
        self.assertEqual(s.run('type keep', fast=True)[0], 'keep: no such file')
        self.assertEqual(s.nes[0x640E], 36)


class TapeWav(unittest.TestCase):
    """tools/tapewav.py: a program as a WAV, read back by the ROM's own reader"""

    def test_round_trip(self):
        import tempfile
        import wave
        import tape_test
        with tempfile.TemporaryDirectory() as tmp:
            src = os.path.join(tmp, 'tick.nxe')
            wav = os.path.join(tmp, 'tick.wav')
            open(src, 'wb').write(TICK)
            subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'tapewav.py'),
                            src, 'tick', wav], check=True, stdout=subprocess.DEVNULL)
            w = wave.open(wav)
            d, rate = w.readframes(w.getnframes()), w.getframerate()
        edges, prev, first = [], None, None
        for k, b in enumerate(d):
            if b == 128:
                continue
            level = 1 if b > 128 else 0
            if prev is None:
                first = level
            elif level != prev:
                edges.append(int(k * tape_test.CPU_HZ / rate))
            prev = level
        prg = open(tape_test.ROM, 'rb').read()[16:]
        bus, mpu = tape_test.machine(prg)
        bus.play = ([20000 + e - edges[0] for e in edges], first)
        self.assertEqual(tape_test.read_file(bus, mpu, tape_test.labels()), ('ok', 'tick', TICK))


if __name__ == '__main__':
    unittest.main(verbosity=2)
