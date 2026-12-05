#!/usr/bin/env python3
"""jacktest and xs at the prompt (src/xs.s), in the cynes emulator.

There's no XS-1 here (nothing plays into the recorder input), so this
checks the commands, their help and their answers with no board there.
tests/xs_test.py checks the protocol itself against a model of XS-1.
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from harness import Sim, NES_INPUT_B  # noqa: E402


class XsShell(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.s = Sim()

    def run_(self, cmd, settle=40):
        return [l for l in self.s.run(cmd, settle=settle, fast=True)
                if l and not l.startswith('C:\\')]

    def test_help(self):
        out = self.run_('help xs')
        self.assertEqual(out[0], 'xs [speed|echo|stream [N]]')
        out = self.run_('help jacktest')
        self.assertEqual(out[0], 'jacktest [out] [wide]')
        out = self.run_('help')
        self.assertIn('XS-1: D:\\ (card) xs jacktest', out)

    def test_drive_d_with_no_xs1(self):
        for cmd in ('dir d:\\', 'type D:\\readme', 'cp d:\\game', 'del d:\\x',
                    'ren d:\\a b', 'run d:\\spin', 'ls d:'):
            self.assertEqual(self.run_(cmd, settle=200), ['no XS-1: no answer on LOAD'], cmd)
        # the C:\\ commands as before, with a D in a name that isn't D:\\
        self.run_('echo hi > dad')
        self.assertEqual(self.run_('cp dad d2'), ['saved 3 bytes'])
        self.assertEqual(self.run_('type d2'), ['hi'])
        self.assertEqual(self.run_('type dad'), ['hi'])
        self.run_('del dad')
        self.run_('del d2')

    def test_no_xs1(self):
        out = self.run_('xs', settle=200)
        self.assertEqual(out, ['no XS-1: no answer on LOAD'])
        out = self.run_('xs stats', settle=200)
        self.assertEqual(out, ['no XS-1: no answer on LOAD'])
        out = self.run_('xs speed 2', settle=200)
        self.assertEqual(out, ['no XS-1: no answer on LOAD'])

    def test_timing(self):
        out = self.run_('xs up 96 40')
        self.assertEqual(out[-1], 'up: B 98 D 40')
        out = self.run_('xs up 128 68')
        self.assertEqual(out[-1], 'up: B 128 D 70')
        out = self.run_('xs up 50 40')
        self.assertEqual(out, ['xs up B D  (B 93+, D 10+)'])
        out = self.run_('xs profile')
        self.assertEqual(out[0], 'down: profile 0')
        self.assertEqual(out[1], ' B 128 E 48 D 68 cycles')
        out = self.run_('xs profile 7')
        self.assertEqual(out, ['xs profile 0|1  or  B E D'])
        out = self.run_('xs what')
        self.assertEqual(out, ['xs: speed echo stream stats', 'profile up (help xs)'])

    def test_jacktest_b_stops(self):
        s = self.s
        s.kbd('jacktest\n', settle=120)
        s.nes.controller = NES_INPUT_B
        s.step(60)
        s.nes.controller = 0
        s.settle(60)
        term = [l for l in s.terminal() if l]
        self.assertIn('no XS-1: play the link test', term)
        self.assertEqual(term[-2], '0 tones measured')
        self.assertTrue(term[-1].startswith('C:\\'))
        out = self.run_('jacktest sideways')
        self.assertEqual(out, ['jacktest [out] [wide]'])

    def test_shell_after(self):
        out = self.run_('echo still here')
        self.assertEqual(out, ['still here'])


if __name__ == '__main__':
    unittest.main(verbosity=2)
