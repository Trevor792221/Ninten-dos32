#!/usr/bin/env python3
"""End-to-end tests: boot NESOS in an emulator and use it via the controller."""
import os
import subprocess
import sys
import time
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from harness import Sim, ROM, ROOT  # noqa: E402
from prog_test import build as build_program  # noqa: E402

VERSION = 'NINTEN-DOS 32 beta build %d' % int(open(os.path.join(ROOT, 'BUILD')).read())
from cynes import NES, NES_INPUT_A, NES_INPUT_B, NES_INPUT_SELECT  # noqa: E402
from cynes import NES_INPUT_START, NES_INPUT_DOWN, NES_INPUT_LEFT, NES_INPUT_RIGHT  # noqa: E402

DIAG = os.path.join(ROOT, 'diag', 'nesdiag.nes')


def label(name):
    lbl = os.path.join(os.path.dirname(ROM), 'nesos.lbl')
    with open(lbl) as f:
        lines = f.readlines()
    for line in lines:
        parts = line.split()
        if parts[2] == '.' + name:
            return int(parts[1], 16)
    raise KeyError(name)


class Boot(unittest.TestCase):
    def test_rom_layout(self):
        with open(ROM, 'rb') as f:
            data = f.read()
        self.assertEqual(len(data), 16 + 8 * 0x4000)
        self.assertEqual(data[:4], b'NES\x1a')
        self.assertEqual(data[4], 8, '128 KB PRG')
        self.assertEqual(data[6] >> 4, 1, 'mapper 1')
        self.assertTrue(data[6] & 2, 'battery')
        self.assertEqual(data[7] & 0x0C, 0x08, 'NES 2.0')
        prg = data[16:]
        bank = lambda n: prg[n * 0x4000:(n + 1) * 0x4000]
        # identical reset stubs + vectors at the end of banks 2-7
        for n in range(2, 7):
            self.assertEqual(bank(n)[-32:], bank(7)[-32:], 'bank %d' % n)
        reset = prg[-4] | prg[-3] << 8
        self.assertEqual(reset, 0xFFE0)
        # NES-Diag in banks 0-2; bank 1 has the same stub with its own NMI/IRQ
        with open(DIAG, 'rb') as f:
            diag = f.read()[16:]
        self.assertEqual(bank(0) + bank(1)[:-32], diag[:0x7FE0])
        self.assertEqual(bank(2)[:0x2000], diag[0x8000:])
        self.assertEqual(bank(1)[-32:-6], bank(7)[-32:-6])
        self.assertEqual(bank(1)[-6:], diag[0x7FFA:0x7FFC] + b'\xe0\xff' + diag[0x7FFE:0x8000])

    def test_boot_screen(self):
        s = Sim()
        self.assertIn('NINTEN-DOS', s.row(1))
        self.assertIn('TASKS:2', s.row(1))
        term = s.terminal()
        self.assertEqual(term[0], 'NINTEN-DOS 32 for the NES.')
        self.assertEqual(term[1], 'self test ok: CPU 2A03 RAM 10K')
        self.assertIn('disk formatted', term)
        self.assertTrue(any(l.startswith('C:\\>') for l in term))
        self.assertIn('A:key B:del START:ret SEL:aA', s.row(28))
        self.assertEqual(s.nes[0x21], 0, 'NTSC detected')
        self.assertEqual(s.nes[0x20], 60)

    def test_boot_screen_progress(self):
        s = Sim.__new__(Sim)
        s.nes, s.frame = NES(ROM), None
        s.step(60)                        # part way through the boot screen
        self.assertEqual(s.terminal()[0], 'NINTEN-DOS 32 starting up.')
        self.assertTrue(s.terminal()[2].startswith('cpu ........ 2A03 ok'))
        bar = s.row(26, raw=True)
        self.assertEqual((bar[1], bar[26]), (ord('['), ord(']')))
        filled = bar[2:26].count(0x01)
        self.assertTrue(0 < filled < 24, filled)
        self.assertEqual(bar[2:26], [0x01] * filled + [0x02] * (24 - filled))
        self.assertEqual(s.row(26)[27:31], '%3d%%' % (filled * 100 // 24))
        s.wait_boot()
        self.assertNotIn('NINTEN-DOS 32 starting up.', s.terminal())
        log = []                          # the log, as it stood at the end
        s2 = Sim.__new__(Sim)
        s2.nes, s2.frame = NES(ROM), None
        for _ in range(400):
            s2.step()
            if s2.row(25).strip() == 'ready':
                log = s2.terminal()
                self.assertEqual(s2.row(26)[27:31], '100%')
                break
        self.assertEqual(log[2:10], [
            'cpu ........ 2A03 ok', 'ram ........ 2K ok', 'wram ....... 8K ok',
            'video ...... NTSC 60Hz', 'keyboard ... pad only',
            'disk ....... formatted', 'clock ...... started', 'shell ...... ready'])

    def test_clock_runs(self):
        s = Sim()
        t0 = s.row(1)[22:30]
        s.step(130)
        self.assertNotEqual(s.row(1)[22:30], t0)


class Shell(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.s = Sim()

    def test_unknown(self):
        self.assertEqual(self.s.run('frob')[0], 'unknown command: frob')

    def test_help(self):
        out = self.s.run('help')
        self.assertTrue(out[0].startswith('files:'))
        self.assertEqual(self.s.run('help new')[:2], ['new FILE', 'create an empty file,'])
        self.assertEqual(self.s.run('help frob')[0], 'no such command')

    def test_repeat_last_command(self):
        self.s.run('calc 2*21')
        self.assertEqual(self.s.run('!')[:2], ['calc 2*21', '= 42'])

    def test_number_tools(self):
        self.assertEqual(self.s.run('hex 255')[0], '$00FF')
        self.assertEqual(self.s.run('dec ff')[0], '255')
        self.assertEqual(self.s.run('dec $1000')[0], '4096')
        for _ in range(5):
            self.assertIn(self.s.run('rand 6')[0], list('012345'))

    def test_calc(self):
        r = self.s.run
        self.assertEqual(r('calc 12*34')[0], '= 408')
        self.assertEqual(r('calc 100 / 7')[0], '= 14')
        self.assertEqual(r('calc 100%7')[0], '= 2')
        self.assertEqual(r('calc 3-5')[0], '= -2')
        self.assertEqual(r('calc 65535+1')[0], '= 0')
        self.assertEqual(r('calc 1/0')[0], 'division by zero')

    def test_symbols_and_case(self):
        out = self.s.run('echo Hi! (A+B)*"x" ~|\\')
        self.assertEqual(out[0], 'Hi! (A+B)*"x" ~|\\')

    def test_backspace(self):
        out = self.s.run('echo abcx\x08d')
        self.assertEqual(out[0], 'abcd')

    def test_time(self):
        self.assertTrue(self.s.run('time 12:34')[0].startswith('time 12:34:0'))
        self.assertEqual(self.s.run('time 25:00')[0], 'time HH:MM')

    def test_mem_and_poke(self):
        out = self.s.run('mem 6400')
        self.assertTrue(out[0].startswith('6400: 4E 4F 53 46 53 01'))
        self.assertEqual(self.s.run('poke 7f00 a5')[0], 'ok')
        self.assertTrue(self.s.run('mem $7f00')[0].startswith('7F00: A5'))
        self.assertTrue(self.s.run('mem 2000')[0].startswith('2000: -- --'))
        self.assertEqual(self.s.run('poke 8000 1')[0], 'protected address')

    def test_theme(self):
        buf = label('palette_buf')
        self.assertEqual(self.s.nes[buf + 1], 0x30, 'black and white by default')
        self.s.run('theme 3')
        self.assertEqual(self.s.nes[buf + 1], 0x27)
        self.s.run('theme 1')
        self.assertEqual(self.s.nes[buf + 1], 0x2A)
        self.assertEqual(self.s.run('theme 5')[0], 'theme 0-4')
        self.s.run('theme 0')
        self.assertEqual(self.s.nes[buf + 1], 0x30)

    def test_ver_uptime(self):
        self.assertEqual(self.s.run('ver')[:3], [VERSION, 'nesp32 not found',
                                                'cpu 2A03 @ NTSC 60Hz'])
        self.assertTrue(self.s.run('up')[0].startswith('up 0:'))

    def test_date_without_nesp32(self):
        out = self.s.run('date')
        self.assertEqual(out[:2], ['date unknown: no nesp32 has', 'set the clock yet'])
        self.assertRegex(out[2], r'^time \d\d:\d\d:\d\d$')
        self.assertEqual(out[3:5], ['zone UTC+0:00', 'nesp32 not found'])
        self.assertEqual(self.s.run('dates')[0], 'unknown command: dates')


class FamicomKeyboard(unittest.TestCase):
    def test_keyboard_queue_feeds_shell(self):
        s = Sim()
        kbq, head = 0x63E4, 0x3A

        def typed(text):
            for ch in text:
                while (s.nes[head] + 1) & 7 == s.nes[0x3B]:
                    s.step(1)            # queue full: let the shell drain it
                h = s.nes[head]
                s.nes[kbq + h] = ord(ch)
                s.nes[head] = (h + 1) & 7
                s.step(1)
        typed('echo Typed on HVC-007\r')
        s.settle()
        term = s.terminal()
        self.assertIn('C:\\>echo Typed on HVC-007', term)
        self.assertEqual(term[term.index('C:\\>echo Typed on HVC-007') + 1], 'Typed on HVC-007')
        typed('calc 6*7xx\x08\x08\r')
        s.settle()
        self.assertIn('= 42', s.terminal())

    def test_absent_in_emulator(self):
        s = Sim()
        self.assertEqual(s.nes[0x3C], 0)
        self.assertEqual(s.run('ver')[5], 'keyboard: pad only')


class Files(unittest.TestCase):
    def test_echo_cat_ls_rm(self):
        s = Sim()
        self.assertEqual(s.run('echo hello > a')[0], 'saved 6 bytes')
        self.assertEqual(s.run('echo world >> a')[0], 'saved 12 bytes')
        self.assertEqual(s.run('cat a')[:2], ['hello', 'world'])
        self.assertEqual(s.run('echo new > a')[0], 'saved 4 bytes')
        self.assertEqual(s.run('cat a')[0], 'new')
        out = s.run('ls')
        self.assertEqual(out[0], 'a         4')
        self.assertEqual(out[1], '1 files, 4480 bytes free')
        self.assertEqual(s.run('rm a')[0], 'deleted')
        self.assertEqual(s.run('cat a')[0], 'a: no such file')
        self.assertEqual(s.run('df')[0], '36/36 blocks free (4608)')

    def test_new_cp_mv_wc_grep(self):
        s = Sim()
        self.assertEqual(s.run('new notes')[:2], ['created notes', 'add text with: edit notes'])
        self.assertEqual(s.run('new notes')[0], 'notes: already exists')
        self.assertEqual(s.run('ls')[0], 'notes     0')
        s.run('edit notes')
        for line in ['buy milk', 'call bob', 'buy eggs']:
            s.run(line)
        self.assertEqual(s.run('.')[0], 'saved 27 bytes')
        self.assertEqual(s.run('wc notes')[0], '3 lines 6 words 27 bytes')
        self.assertEqual(s.run('grep buy notes')[:2], ['buy milk', 'buy eggs'])
        self.assertEqual(s.run('grep zzz notes')[0], 'no match')
        self.assertEqual(s.run('cp notes n2')[0], 'saved 27 bytes')
        self.assertEqual(s.run('mv n2 todo')[0], 'renamed')
        self.assertEqual(s.run('mv todo notes')[0], 'notes: already exists')
        self.assertEqual(s.run('mv nope x')[0], 'nope: no such file')
        self.assertEqual(s.run('cat todo')[:3], ['buy milk', 'call bob', 'buy eggs'])
        self.assertEqual(s.run('ls')[:2], ['notes     27', 'todo      27'])

    def test_script_size_and_xs_bytes(self):
        # 432 bytes at most: the script buffer's last 16 are XS-1's ($7FB0)
        s = Sim()
        for i in range(16):
            s.nes[0x7FB0 + i] = 0xA0 + i
        body = (b'# ' + b'x' * 60 + b'\n') * 6               # 378 bytes
        body += b'#' * (432 - len(body) - 17) + b'\necho script ran\n'
        self.assertEqual(len(body), 432)
        s.put_file('big', body)
        s.put_file('big2', body + b'#')
        self.assertEqual(s.run('sh big', settle=60)[0], 'script ran')
        self.assertEqual(s.run('sh big2')[0], 'script too big (max 432)')
        self.assertEqual([s.nes[0x7FB0 + i] for i in range(16)], [0xA0 + i for i in range(16)])

    def test_scripts_and_autorun(self):
        s = Sim()
        s.run('edit hi')
        for line in ['# a comment', 'echo hello from script', 'calc 6*7', 'sh hi']:
            s.run(line)
        s.run('.')
        self.assertEqual(s.run('sh hi', settle=60)[:3],
                         ['hello from script', '= 42', 'scripts cannot nest'])
        s.run('edit autorun')
        s.run('echo autorun ok')
        s.run('.')
        s.nes.reset()
        s.wait_boot()
        self.assertEqual(s.terminal()[3:5], ['running autorun', 'autorun ok'])
        s.nes.reset()                     # holding a button skips autorun
        s.nes.controller = 0x01
        s.wait_boot()
        s.nes.controller = 0
        s.step(5)
        self.assertNotIn('running autorun', s.terminal())

    def test_editor(self):
        s = Sim()
        s.run('edit notes')
        for line in ['first line', 'second', '.d', 'third']:
            s.run(line)
        self.assertEqual(s.run('.l')[:2], ['first line', 'third'])
        self.assertEqual(s.run('.')[0], 'saved 17 bytes')
        self.assertEqual(s.run('cat notes')[:2], ['first line', 'third'])

    def test_persists_across_reset(self):
        s = Sim()
        s.run('echo keep me > k')
        s.nes.reset()
        s.wait_boot()
        self.assertNotIn('disk formatted', s.terminal())
        self.assertEqual(s.run('cat k')[0], 'keep me')
        s.enter('reboot', settle=10)
        s.wait_boot()
        self.assertEqual(s.terminal()[3], 'C:\\>')
        self.assertEqual(s.run('cat k')[0], 'keep me')
        self.assertEqual(s.run('format yes')[0], 'disk formatted')
        self.assertEqual(s.run('cat k')[0], 'k: no such file')

    def test_big_file(self):
        s = Sim()
        s.run('edit big')
        for _ in range(37):
            s.run('abcdefghijklmnopqrstuvwxyz')
        self.assertEqual(s.run('abcdefghijklmnopqrstuvwxyz')[0], 'buffer full')
        self.assertEqual(s.run('.')[0], 'saved 1024 bytes')
        s.enter('cat big')
        term = s.terminal()
        self.assertEqual(term[-3], 'abcdefghijklmnopqrstuvwxyz')
        self.assertEqual(term[-2], 'abcdefghijklmnopqrstuvwxy')
        self.assertEqual(s.run('df')[0], '28/36 blocks free (3584)')

    def test_disk_full(self):
        s = Sim()
        fat = 0x6510
        for b in range(35):              # simulate a nearly full disk
            s.nes[fat + b] = 0xFF
        self.assertEqual(s.run('echo one > a')[0], 'saved 4 bytes')
        self.assertEqual(s.run('echo two > b')[0], 'disk full')
        self.assertEqual(s.run('echo three > a')[0], 'saved 6 bytes')  # reuses blocks
        self.assertEqual(s.run('cat a')[0], 'three')

    def test_directory_full(self):
        s = Sim()
        for i in range(16):
            self.assertTrue(s.run('echo %d > f%d' % (i, i))[0].startswith('saved'))
        self.assertEqual(s.run('echo x > g')[0], 'directory full')
        self.assertEqual(s.run('cat f15')[0], '15')


class Tasks(unittest.TestCase):
    """Tasks: the programs are loaded from the disk (prog_test.py has more)"""

    def test_spawn_ps_kill(self):
        s = Sim()
        s.put_file('forever', build_program('forever'))
        for task in (3, 4, 5):
            self.assertEqual(s.run('run forever')[0], 'started as task %d' % task)
        self.assertEqual(s.run('run forever')[0], 'no free task slot')
        self.assertIn('TASKS:5', s.row(1))
        ps = s.run('ps')
        self.assertEqual(ps[0], 'ID NAME   STATE')
        self.assertEqual(ps[1], '0  idle   idle')
        self.assertTrue(ps[4].startswith('3  forever'))
        self.assertEqual(s.run('kill 3')[0], 'killed')
        self.assertEqual(s.row(2)[1:11].strip(), '')
        self.assertEqual(s.nes[0x200 + (3 + 8) * 4], 0xFF, "kill hides the task's sprite")
        self.assertEqual(s.run('kill 3')[0], 'no such task')
        for n in (0, 1, 2):                   # the system tasks stay
            self.assertEqual(s.run('kill %d' % n)[:2],
                             ['task %d is a system task' % n, "and can't be killed"])
        self.assertEqual(s.run('kill 6')[0], 'kill 3-5 (see ps)')
        self.assertEqual(s.run('kill')[0], 'kill 3-5 (see ps)')
        clock = s.row(1)[21:31]
        s.step(70)
        self.assertNotEqual(s.row(1)[21:31], clock, 'the status bar clock runs on')
        self.assertTrue(s.run('ps')[3].startswith('2  clock'))
        self.assertEqual(s.run('run forever')[0], 'started as task 3')
        self.assertEqual(s.run('run x')[0], 'no such program')


class Basic(unittest.TestCase):
    """The BASIC interpreter, typed through the keyboard queue."""

    def basic(self):
        s = Sim()
        self.assertEqual(s.run('basic', fast=True)[0], 'NES BASIC  928 bytes free')
        return s

    def prog(self, s, *lines):
        for line in lines:
            s.kbd(line + '\n', settle=10)

    def test_expressions(self):
        s = self.basic()
        r = lambda e: s.run('?' + e, fast=True)[0]
        self.assertEqual(r('1+2*3'), '7')
        self.assertEqual(r('(1+2)*3'), '9')
        self.assertEqual(r('-7/2;7%-3;-7%3'), '-31-1')
        self.assertEqual(r('5>3;2<>2;4<=4;3>=9'), '1010')
        self.assertEqual(r('abs(-5)*1000'), '5000')
        self.assertEqual(r('1+(2*(3-(4+5)))'), '-11')
        self.assertEqual(r('((((1))))'), '?too deep')
        self.assertEqual(r('1/0'), '?division by zero')
        self.assertEqual(r('1+'), '?syntax error')
        self.assertTrue(0 <= int(r('rnd(6)')) < 6)

    def test_variables_print_and_case(self):
        s = self.basic()
        s.run('a=6:LET B=7', fast=True)
        self.assertEqual(s.run('PRINT a*b;"!", "x"', fast=True)[0], '42!     x')
        self.assertEqual(s.run('poke 1792,a+b:?peek(1792)', fast=True)[0], '13')

    def test_program_flow(self):
        s = self.basic()
        self.prog(s, '10 gosub 100',
                  '20 for i=3 to 1 step -1',
                  '30 for j=1 to 2:?i*10+j;',
                  '35 ?" ";:next',
                  '40 next i:?',
                  '50 if i=0 then 70',
                  '60 ? "bad"',
                  '70 end',
                  '100 ? "sub":return')
        self.assertEqual(s.run('run', fast=True)[:2], ['sub', '31 32 21 22 11 12'])

    def test_editing_lines(self):
        s = self.basic()
        self.prog(s, '20 ? "b"', '10 ? "a"', '30 ? "c"', '20 ? "B"', '30')
        self.assertEqual(s.run('list', fast=True)[:3], ['10 ? "a"', '20 ? "B"', ']'])
        self.assertEqual(s.run('goto 99', fast=True)[0], '?no such line')
        self.assertEqual(s.run('run', fast=True)[:2], ['a', 'B'])

    def test_errors_name_the_line(self):
        s = self.basic()
        self.prog(s, '10 x=1', '20 return')
        self.assertEqual(s.run('run', fast=True)[0], '?return without gosub in 20')
        self.prog(s, '20 next')
        self.assertEqual(s.run('run', fast=True)[0], '?next without for in 20')

    def test_input(self):
        s = self.basic()
        self.prog(s, '10 input "n";n', '20 ? n*2')
        s.kbd('run\n')
        s.kbd('x\n')
        s.kbd('-21\n')
        term = s.terminal()
        self.assertIn('n? x', term)
        self.assertIn('number please', term)
        self.assertEqual(term[term.index('? -21') + 1], '-42')

    def test_select_breaks_a_loop(self):
        s = self.basic()
        self.prog(s, '10 goto 10')
        s.kbd('run\n')
        s.press(NES_INPUT_SELECT)
        s.settle()
        self.assertIn('break in 10', s.terminal())
        self.assertEqual(s.run('?1', fast=True)[0], '1')

    def test_save_load_and_run_from_shell(self):
        s = self.basic()
        self.prog(s, '10 for i=1 to 3', '20 ? i;', '30 next:?')
        self.assertEqual(s.run('save count', fast=True)[0], 'saved 34 bytes')
        s.run('new', fast=True)
        self.assertEqual(s.run('list', fast=True)[0], ']')
        self.assertEqual(s.run('load count', fast=True)[0], 'loaded')
        self.assertEqual(s.run('run', fast=True)[0], '123')
        self.assertEqual(s.run('load nope', fast=True)[0], '?file not found')
        s.run('bye', fast=True)
        self.assertEqual(s.run('cat count', fast=True)[0], '10 for i=1 to 3')
        self.assertEqual(s.run('basic count', fast=True)[:2], ['123', 'C:\\>'])

    def test_out_of_memory(self):
        s = self.basic()
        for n in range(1, 40):
            s.kbd('%d rem %s\n' % (n, 'x' * 20), settle=2)
        s.settle()
        self.assertIn('?out of memory', s.terminal())
        s.run('bye', fast=True)
        self.assertEqual(s.run('basic', fast=True)[0], 'NES BASIC  928 bytes free')


class DataRecorder(unittest.TestCase):
    """Shell and BASIC side of the tape commands.  The emulator has no
    recorder, so saving writes into the void and loading is cancelled;
    tests/tape_test.py checks the signal itself."""

    def test_tsave_and_cancelled_tload(self):
        s = Sim()
        s.run('echo hi > f', fast=True)
        clock = s.row(1)[22:30]
        out = s.run('tsave f', settle=400, fast=True)
        self.assertEqual(out[:2], ['saving f...', 'saved 3 bytes to tape'])
        self.assertEqual(s.run('tsave nope', fast=True)[0], 'nope: no such file')
        s.kbd('tload\n', settle=60)
        s.press(NES_INPUT_B)
        s.settle(60)
        term = s.terminal()
        self.assertEqual(term[term.index('C:\\>tload') + 1:term.index('C:\\>tload') + 3],
                         ['press PLAY  (B cancels)', 'cancelled'])
        self.assertEqual([l for l in term if l][-1], 'C:\\>', 'B is not also a backspace')
        s.step(70)
        self.assertNotEqual(s.row(1)[22:30], clock, 'clock runs again')
        self.assertEqual(s.run('ver', fast=True)[0], VERSION)

    def test_basic_csave_cload(self):
        s = Sim()
        s.run('basic', fast=True)
        s.kbd('10 ? 1\n', settle=10)
        self.assertEqual(s.run('csave one', settle=400, fast=True)[:2],
                         ['saving one...', 'saved 7 bytes to tape'])
        s.kbd('cload\n', settle=60)
        s.press(NES_INPUT_B)
        s.settle(60)
        self.assertIn('cancelled', s.terminal())
        self.assertEqual(s.run('list', fast=True)[0], '10 ? 1')


class Bios(unittest.TestCase):
    """The BIOS setup screen: hold SELECT + START at power-on."""

    def bios(self, s):
        s.nes.controller = NES_INPUT_SELECT | NES_INPUT_START
        for _ in range(300):
            s.step()
            if s.terminal()[0] == 'NINTEN-DOS 32 BIOS SETUP':
                break
        s.step(20)
        s.nes.controller = 0
        s.settle(20)
        return s.terminal()

    def test_screen_and_settings(self):
        s = Sim.__new__(Sim)
        s.nes, s.frame = NES(ROM), None
        term = self.bios(s)
        self.assertEqual(term[2:9], [
            'cpu           Ricoh 2A03', 'clock         1.79 MHz  NTSC',
            'ram           2048 bytes ok', 'cart ram      8192 bytes ok',
            'self test     passed', 'disk free     4608 bytes',
            'nesp32        not found'])
        self.assertEqual(term[9:16], ['> hour        00', '  minute      00',
                                      '  clock       24-hour',
                                      '  time zone   UTC+0:00',
                                      '  summer time off', '  diagnostics',
                                      '  exit'])
        for b in [NES_INPUT_RIGHT] * 14 + [NES_INPUT_DOWN] + [NES_INPUT_LEFT] * 2:
            s.press(b)
        s.press(NES_INPUT_DOWN)
        s.press(NES_INPUT_RIGHT)              # 12-hour clock
        s.settle(20)
        term = s.terminal()
        self.assertEqual(term[9:12], ['  hour        02 PM', '  minute      58',
                                      '> clock       12-hour'])
        self.assertTrue(term[17].startswith('time now      02:58:'))
        s.press(NES_INPUT_START)
        s.wait_boot()                         # then the normal boot
        self.assertIn('disk formatted', s.terminal())
        self.assertRegex(s.row(1)[21:31], r'02:58:\d\dPM')
        self.assertRegex(s.run('time', fast=True)[0], r'^time 02:58:\d\d PM$')
        s.run('time 9:05', fast=True)
        self.assertRegex(s.row(1)[21:31], r'09:05:\d\dAM')

        s.nes.reset()                         # the setting is kept, the
        s.wait_boot()                         # time is not (no RTC)
        self.assertRegex(s.row(1)[21:31], r'12:00:\d\dAM')
        self.bios_after_reset(s)

    def bios_after_reset(self, s):
        s.nes.reset()
        term = self.bios(s)
        self.assertEqual(term[11], '  clock       12-hour')
        s.press(NES_INPUT_DOWN)
        s.press(NES_INPUT_DOWN)
        s.press(NES_INPUT_LEFT)               # back to 24 hours
        s.press(NES_INPUT_DOWN)
        for b in [NES_INPUT_LEFT] * 25:       # UTC-6:15 ...
            s.press(b)
        s.press(NES_INPUT_RIGHT)              # ... UTC-6:00
        s.press(NES_INPUT_DOWN)
        s.press(NES_INPUT_RIGHT)              # summer time on, then US rule
        s.press(NES_INPUT_RIGHT)
        s.settle(20)
        self.assertEqual(s.terminal()[12:14], ['  time zone   UTC-6:00',
                                               '> summer time US rule'])
        s.press(NES_INPUT_DOWN)
        s.press(NES_INPUT_RIGHT)              # nothing to change here
        s.press(NES_INPUT_DOWN)
        s.press(NES_INPUT_A)                  # A on "exit"
        s.wait_boot()
        self.assertRegex(s.row(1)[21:31], r' 00:00:\d\d ')

    def test_plain_boot_skips_it(self):
        s = Sim()
        self.assertNotIn('NINTEN-DOS 32 BIOS SETUP', s.terminal())

    def test_diagnostics(self):
        s = Sim.__new__(Sim)
        s.nes, s.frame = NES(ROM), None
        self.bios(s)
        for _ in range(5):
            s.press(NES_INPUT_DOWN)
        s.press(NES_INPUT_A)                  # A on "diagnostics"
        Diag.check_diag_runs(self, s)


class Diag(unittest.TestCase):
    """The diag command restarts into NES-Diag; RESET comes back."""

    def check_diag_runs(self, s):
        """After a while NES-Diag's results screen must look exactly as it
        does when NES-Diag runs on its own cartridge: all tests passed."""
        ref = NES(DIAG)
        for _ in range(400):
            want = ref.step()
        s.step(400)
        self.assertTrue((s.frame == want).all(), 'NES-Diag screen differs')

    def test_diag_and_back(self):
        s = Sim()
        self.assertEqual(s.run('help diag', fast=True)[:2],
                         ['diag', 'restart into NES-Diag, the'])
        s.run('echo still here > k', fast=True)
        s.kbd('diag\n', settle=0)
        self.check_diag_runs(s)
        s.nes.reset()                         # RESET: back to NESOS
        s.wait_boot()
        self.assertEqual(s.run('cat k', fast=True)[0], 'still here')
        self.assertEqual(s.run('calc 6*7', fast=True)[0], '= 42')


class Hardware(unittest.TestCase):
    """Checks for things emulators forgive but real consoles do not."""

    def _script(self, name):
        here = os.path.dirname(os.path.abspath(__file__))
        r = subprocess.run([sys.executable, os.path.join(here, name)],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_nmi_fits_in_vblank(self):
        self._script('nmi_timing.py')

    def test_boots_from_any_mmc1_state(self):
        self._script('mmc1_boot.py')

    def test_family_basic_keyboard_driver(self):
        self._script('famikey_test.py')

    def test_boot_self_test_catches_faults(self):
        self._script('post_test.py')

    def test_data_recorder_round_trip(self):
        self._script('tape_test.py')


if __name__ == '__main__':
    t = time.time()
    unittest.main(verbosity=2, exit=False)
    print('%.1fs' % (time.time() - t))
