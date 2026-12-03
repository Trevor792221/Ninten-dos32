#!/usr/bin/env python3
"""Exercise the Family BASIC keyboard driver against a model of the keyboard.

The model follows the HVC-007 protocol as implemented by Mesen: $4016 bit 0
resets to row 0, bit 1 selects the column (1 -> 0 advances the row, wrapping
after the keyless 10th row), bit 2 enables the matrix; $4017 bits 1-4 read
the selected row/column with 0 = held, and read 0 while disabled.  It also
asserts the driver honours the documented settle times (>= 50 cycles between
column select and read).
"""
import os
import re
import sys
import unittest
from py65.devices.mpu6502 import MPU

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROM = os.path.join(ROOT, 'build', 'nesos.nes')
LBL = os.path.join(ROOT, 'build', 'nesos.lbl')

MATRIX = ('F8 Return [ ] Kana RShift Yen Stop F7 @ : ; _ / - ^ F6 O L K . , P 0 '
          'F5 I U J M N 9 8 F4 Y G H B V 7 6 F3 T R D F C 5 4 F2 W S A X Z E 3 '
          'F1 Esc Q Ctrl LShift Grph 1 2 ClrHome Up Right Left Down Space Del Ins').split()
assert len(MATRIX) == 72

KBQ, KBQ_HEAD, KBQ_TAIL, KBD_PRESENT = 0x63E4, 0x3A, 0x3B, 0x3C


def labels():
    out = {}
    with open(LBL) as f:
        for line in f:
            m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
            if m:
                out[m.group(2)] = int(m.group(1), 16)
    return out


class Bus:
    """Flat 64 KB memory with the keyboard (or another device) on $4016/7."""

    def __init__(self, prg, device):
        self.mem = bytearray(0x10000)
        self.mem[0x8000:] = prg[-0x8000:]      # NESOS: banks 6-7
        self.device = device
        self.mpu = None

    def __getitem__(self, a):
        if isinstance(a, slice):
            return [self[i] for i in range(*a.indices(0x10000))]
        if a == 0x4017:
            return self.device.read(self.mpu.processorCycles)
        return self.mem[a]

    def __setitem__(self, a, v):
        if isinstance(a, slice):
            for i, x in zip(range(*a.indices(0x10000)), v):
                self[i] = x
            return
        if a == 0x4016:
            self.device.write(v, self.mpu.processorCycles)
        if a < 0x8000:
            self.mem[a] = v


class Out0:
    """OUT0 as the nesp32 on port 2 sees it: it must rest high."""

    def __init__(self):
        self.out0 = 1
        self.falls = 0
        self.low_at = None
        self.longest_low = 0

    def out0_write(self, v, cyc):
        bit = v & 1
        if bit == 0 and self.out0 == 1:
            self.falls += 1
            self.low_at = cyc
        if bit == 1 and self.out0 == 0:
            self.longest_low = max(self.longest_low, cyc - self.low_at)
        self.out0 = bit


class Keyboard(Out0):
    def __init__(self):
        Out0.__init__(self)
        self.row = self.col = 0
        self.enabled = False
        self.held = set()
        self.last_select = -1000
        self.min_settle = 10 ** 9

    def write(self, v, cyc):
        self.out0_write(v, cyc)
        prev = self.col
        self.col = (v >> 1) & 1
        if prev and not self.col:
            self.row = (self.row + 1) % 10
        if v & 1:
            self.row = 0
        self.enabled = bool(v & 4)
        self.last_select = cyc

    def read(self, cyc):
        self.min_settle = min(self.min_settle, cyc - self.last_select)
        if not self.enabled:
            return 0
        if self.row == 9:
            return 0x1E
        keys = MATRIX[self.row * 8 + self.col * 4: self.row * 8 + self.col * 4 + 4]
        v = 0
        for i, k in enumerate(keys):
            if k not in self.held:
                v |= 2 << i
        return v


class Constant(Out0):
    """Something else on the port: nothing ($00) or a Zapper ($08)."""

    def __init__(self, value):
        Out0.__init__(self)
        self.value = value

    def write(self, v, cyc):
        self.out0_write(v, cyc)

    def read(self, cyc):
        return self.value


class Driver:
    def __init__(self, device):
        self.lab = labels()
        with open(ROM, 'rb') as f:
            prg = f.read()[16:]
        self.bus = Bus(prg, device)
        self.mpu = MPU(memory=self.bus)
        self.bus.mpu = self.mpu
        self.device = device
        self.call('kbd_init')

    def call(self, name):
        sentinel = 0x0300
        self.mpu.sp = 0xFF
        ret = sentinel - 1
        self.bus.mem[0x01FF] = ret >> 8
        self.bus.mem[0x01FE] = ret & 0xFF
        self.mpu.sp = 0xFD
        self.mpu.pc = self.lab[name]
        for _ in range(100000):
            if self.mpu.pc == sentinel:
                return
            self.mpu.step()
        raise RuntimeError('routine did not return')

    def frames(self, n=1):
        """The NMI's input part, as Ninten-dos 32 makes it (read_input)"""
        for _ in range(n):
            self.call('read_input')
            self.bus.mem[0x15] = (self.bus.mem[0x15] + 1) & 0xFF   # frame_lo

    def queue(self):
        out = ''
        m = self.bus.mem
        while m[KBQ_TAIL] != m[KBQ_HEAD]:
            out += chr(m[KBQ + m[KBQ_TAIL]])
            m[KBQ_TAIL] = (m[KBQ_TAIL] + 1) & 7
        return out

    def tap(self, *keys):
        self.device.held |= set(keys)
        self.frames(2)
        self.device.held -= set(keys)
        self.frames(2)
        return self.queue()


class FamilyBasicKeyboard(unittest.TestCase):
    def setUp(self):
        self.kb = Keyboard()
        self.d = Driver(self.kb)
        self.d.frames(50)               # found by the probe within 48 frames

    def test_present(self):
        self.assertEqual(self.d.bus.mem[KBD_PRESENT], 1)
        self.assertEqual(self.d.queue(), '')

    def test_every_key(self):
        expect = {
            'Return': '\r', 'Del': '\x08', 'Space': ' ', 'Yen': '\\',
            '[': '[', ']': ']', '@': '@', ':': ':', ';': ';', '_': '_',
            '/': '/', '-': '-', '^': '^', '.': '.', ',': ',',
        }
        for k in MATRIX:
            if len(k) == 1 and k.isalnum():
                expect[k] = k.lower()
        for k in MATRIX:
            got = self.d.tap(k)
            self.assertEqual(got, expect.get(k, ''), k)

    def test_shift(self):
        shifted = {'1': '!', '2': '"', '3': '#', '4': '$', '5': '%', '6': '&',
                   '7': "'", '8': '(', '9': ')', 'A': 'A', 'Z': 'Z', '[': '{',
                   ']': '}', ';': '+', ':': '*', '@': '`', '-': '=', '^': '~',
                   ',': '<', '.': '>', '/': '?', 'Yen': '|'}
        for shift in ('LShift', 'RShift'):
            for k, v in shifted.items():
                self.assertEqual(self.d.tap(shift, k), v, (shift, k))

    def test_typing_and_rollover(self):
        out = ''
        for k in 'HELLO':
            out += self.d.tap(k)
        self.assertEqual(out, 'hello')
        # press A, then B while A is still held: both register once
        self.kb.held = {'A'}
        self.d.frames(1)
        self.kb.held = {'A', 'B'}
        self.d.frames(1)
        self.kb.held = set()
        self.d.frames(1)
        self.assertEqual(self.d.queue(), 'ab')

    def test_auto_repeat(self):
        self.kb.held = {'Del'}
        self.d.frames(19)
        self.assertEqual(self.d.queue(), '\x08')
        self.d.frames(1 + 4 * 3)
        self.assertEqual(self.d.queue(), '\x08' * 4)
        self.kb.held = set()
        self.d.frames(10)
        self.assertEqual(self.d.queue(), '')

    def test_queue_overflow_drops(self):
        for k in 'QWERTYUIOP':
            self.kb.held = {k}
            self.d.frames(1)
            self.kb.held = set()
            self.d.frames(1)
        self.assertEqual(self.d.queue(), 'qwertyu')   # 8-slot ring keeps 7

    def test_too_many_keys_rejected(self):
        self.kb.held = set('ABCDEFGH')
        self.d.frames(1)
        self.assertEqual(self.d.bus.mem[KBD_PRESENT], 0)
        self.assertEqual(self.d.queue(), '')

    def test_settle_time(self):
        self.assertGreaterEqual(self.kb.min_settle, 50)


class Line(unittest.TestCase):
    """OUT0 is the nesp32's line: it rests high, and falls once a frame."""

    def test_with_keyboard(self):
        kb = Keyboard()
        d = Driver(kb)
        d.frames(50)
        self.assertEqual(d.bus.mem[KBD_PRESENT], 1)
        kb.falls, kb.longest_low = 0, 0
        d.frames(10)
        self.assertEqual(kb.falls, 10)
        self.assertEqual(kb.out0, 1)
        print('\nwith a keyboard OUT0 is low for %d cycles a frame' % kb.longest_low)
        self.assertLess(kb.longest_low, 2000)

    def test_without_keyboard(self):
        dev = Constant(0)
        d = Driver(dev)
        d.frames(64)
        self.assertEqual(dev.falls, 64)
        self.assertEqual(dev.out0, 1)
        self.assertLess(dev.longest_low, 200)

    def test_keyboard_plugged_in_and_out(self):
        kb = Keyboard()
        dev = Constant(0)
        d = Driver(dev)
        d.frames(40)
        self.assertEqual(d.bus.mem[KBD_PRESENT], 0)
        d.bus.device = kb
        d.frames(50)
        self.assertEqual(d.bus.mem[KBD_PRESENT], 1)
        d.bus.device = dev
        d.frames(1)
        self.assertEqual(d.bus.mem[KBD_PRESENT], 0)
        self.assertEqual(d.queue(), '')


class OtherDevices(unittest.TestCase):
    def test_nothing_or_zapper_ignored(self):
        for value in (0x00, 0x08, 0x10, 0x1E):
            d = Driver(Constant(value))
            d.frames(30)
            self.assertEqual(d.bus.mem[KBD_PRESENT], 0, hex(value))
            self.assertEqual(d.queue(), '', hex(value))

    def test_scan_cost(self):
        d = Driver(Keyboard())
        d.frames(50)
        d.device.held = {'A'}
        c0 = d.mpu.processorCycles
        d.frames(1)
        cost = d.mpu.processorCycles - c0
        print('\nkeyboard scan: %d cycles per frame' % cost)
        self.assertLess(cost, 4000)


if __name__ == '__main__':
    unittest.main(verbosity=2)
