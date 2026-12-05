#!/usr/bin/env python3
"""The nesp32 command's setup screen (src/setup.s), on py65.

The setup runs from bank 3 with a model nesp32 on the line that has NET
(Wi-Fi) and KBD (a Bluetooth keyboard), written from nesp32's
docs/PROTOCOL.md.  Each frame the setup sleeps, the NMI's link code
(net_poll) runs, as on the console; the controller and the typed lines come
from a script.  It checks what goes over the line (the name and password in
pieces, a JOIN, a PAIR, each done once), what the screen shows, and that the
password is wiped and the hello is back to HTTP alone when it ends.
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nesp_test import Nesp32, Console, ROM, NTSC_FRAME, FRAME_LO, NOW  # noqa: E402

SCREEN = 0x6000
LINEBUF_LEN = 0x45
A, B, UP, DOWN = 0x80, 0x40, 0x08, 0x04
FILEBUF = 0x0400
PW = FILEBUF + 0x250
MB = 0x63F4
NET_CFG = MB + 7


class Stick(Nesp32):
    """A nesp32 with NET and KBD."""

    def __init__(self, **kw):
        super().__init__(seconds=NOW, **kw)
        self.nets = [(b'Cafe', -70 & 255, 0, 6), (b'HomeNet', -48 & 255, 1, 11),
                     (b'Corp', -80 & 255, 2, 1)]
        self.wifi, self.why, self.joined = 1, 0, b''
        self.name, self.password = b'', b''
        self.scan_polls = None
        self.join_polls = 0
        self.kbd = 2
        self.kbd_busy = 1
        self.kbd_polls = 0
        self.kbd_name = b''
        self.found = [(b'Keychron K3', -55 & 255)]
        self.ops = []

    def service(self, svc, op, p):
        self.ops.append((svc, op, p))
        if svc == 1:
            if op == 0:
                if self.wifi == 2:
                    self.join_polls -= 1
                    if self.join_polls <= 0:
                        ok = self.password == b'secret' and self.name == b'HomeNet'
                        self.wifi, self.why = (3, 0) if ok else (4, 1)
                        self.joined = self.name if ok else b''
                name = self.joined or self.name
                return 0, [self.wifi, self.why, -50 & 255, 192, 168, 1, 42, len(name)] + list(name)
            if op == 1:
                self.scan_polls = 2
                return 0, []
            if op == 2:
                if self.scan_polls is None:
                    return 0, [0, 0]
                self.scan_polls -= 1
                return 0, [1 if self.scan_polls > 0 else 2, len(self.nets)]
            if op == 3:
                n, sig, auth, ch = self.nets[p[0]]
                return 0, [p[0], sig, auth, ch, len(n)] + list(n)
            if op == 4:
                self.name = self.name[:p[0]] + p[1:]
                return 0, []
            if op == 5:
                self.password = self.password[:p[0]] + p[1:]
                return 0, []
            if op == 6:
                assert p[0] == len(self.name) and p[1] == len(self.password), p
                self.wifi, self.join_polls = 2, 2
                return 0, []
            if op == 7:
                self.wifi, self.joined, self.name, self.password = 0, b'', b'', b''
                return 0, []
        if svc == 6:
            if op == 0:
                if self.kbd == 5:
                    self.kbd_polls -= 1
                    if self.kbd_polls <= 0:
                        self.kbd = 6
                if self.kbd == 7:
                    self.kbd_polls -= 1
                    if self.kbd_polls <= 0:
                        self.kbd = 4
                found = len(self.found) if self.kbd in (5, 6) else 0
                return 0, [self.kbd, found, len(self.kbd_name)] + list(self.kbd_name)
            if op == 2:
                if self.kbd_busy:
                    self.kbd_busy -= 1
                    return 0x83, []
                self.kbd, self.kbd_polls = 5, 2
                return 0, []
            if op == 3:
                n, sig = self.found[p[0]]
                return 0, [p[0], sig, len(n)] + list(n)
            if op == 4:
                self.kbd, self.kbd_polls = 7, 2
                self.kbd_name = self.found[p[0]][0]
                return 0, []
            if op == 5:
                self.kbd, self.kbd_name = 2, b''
                return 0, []
        return 0x81, []


class Setup(Console):
    def __init__(self, line, pads, lines):
        super().__init__(line)
        prg = open(ROM, 'rb').read()[16:]
        self.m[0x8000:0xC000] = prg[3 * 0x4000:4 * 0x4000]     # bank 3 in (setup.s)
        self.pads, self.lines = list(pads), list(lines)
        self.shots = []
        self.frames = 0
        self.worst = 0                  # the NMI's longest link part

    def terminal(self):
        rows = []
        for r in range(4, 22):
            b = self.m[SCREEN + r * 32 + 1:SCREEN + r * 32 + 31]
            rows.append(''.join(chr(x & 0x7F) if 32 <= (x & 0x7F) < 127 else '#' for x in b).rstrip())
        return rows

    def rts(self):
        mpu = self.mpu
        lo = self.m[0x100 + ((mpu.sp + 1) & 0xFF)]
        hi = self.m[0x100 + ((mpu.sp + 2) & 0xFF)]
        mpu.sp = (mpu.sp + 2) & 0xFF
        mpu.pc = ((hi << 8 | lo) + 1) & 0xFFFF

    def nmi_frames(self, n):
        mpu = self.mpu
        saved = (mpu.pc, mpu.sp, mpu.a, mpu.x, mpu.y, mpu.p)
        stack = bytes(self.m[0x100:0x200])
        for _ in range(n):
            self.mpu.sp = 0xFD
            cost = self.call('net_poll')
            self.worst = max(self.worst, cost)
            self.mpu.processorCycles += NTSC_FRAME - cost
            self.m[FRAME_LO] = (self.m[FRAME_LO] + 1) & 0xFF
            self.frames += 1
        self.m[0x100:0x200] = stack
        mpu.pc, mpu.sp, mpu.a, mpu.x, mpu.y, mpu.p = saved

    def run(self, limit=40_000_000):
        lab = self.lab
        sleep, pad_pop, readline = lab['sleep'], lab['pad_pop'], lab['readline']
        sentinel = 0x0300
        self.m[0x01FF], self.m[0x01FE] = (sentinel - 1) >> 8, (sentinel - 1) & 0xFF
        mpu = self.mpu
        mpu.sp = 0xFD
        mpu.pc = lab['setup_main']
        idle = 0
        for _ in range(limit):
            pc = mpu.pc
            if pc == sentinel:
                return
            if pc == sleep:
                self.nmi_frames(mpu.a or 1)
                self.rts()
                continue
            if pc == pad_pop:
                idle += 1
                if idle > 3 and self.pads:          # let the screen settle first
                    self.shots.append(self.terminal())
                    mpu.a = self.pads.pop(0)
                    idle = 0
                else:
                    mpu.a = 0
                    if idle > 2000:
                        raise AssertionError('waiting for a button:\n' + '\n'.join(self.terminal()))
                mpu.p = (mpu.p & ~0x02) | (0x02 if mpu.a == 0 else 0)
                self.rts()
                continue
            if pc == readline:
                self.shots.append(self.terminal())
                text = self.lines.pop(0).encode()
                lb = lab['linebuf']
                for i, ch in enumerate(text):
                    self.m[lb + i] = ch
                self.m[lb + len(text)] = 0
                self.m[LINEBUF_LEN] = len(text)
                self.rts()
                continue
            mpu.step()
        raise AssertionError('setup did not end')


def seen(shots, text):
    return any(text in row for shot in shots for row in shot)


class SetupScreen(unittest.TestCase):
    def test_join_from_a_scan(self):
        line = Stick()
        # menu: join a network; the list: down to HomeNet; password; done
        s = Setup(line, [A, DOWN, A, B], ['sec', 'ret', ''])
        s.run()
        net = [(op, p) for svc, op, p in line.ops if svc == 1]
        self.assertIn((4, b'\x00HomeNet'), net)
        self.assertEqual([p for op, p in net if op == 5], [b'\x00secret'])   # typed in two pieces, sent in one
        self.assertEqual([p for op, p in net if op == 6], [bytes([7, 6])])
        self.assertEqual(line.wifi, 3)
        self.assertTrue(seen(s.shots, 'HomeNet'), s.shots)
        self.assertTrue(seen(s.shots, 'Cafe'))
        last = s.shots[-1]
        self.assertTrue(any('joined' in r for r in last), last)
        self.assertTrue(any('192.168.1.42' in r for r in last), last)
        self.assertEqual(bytes(s.m[PW:PW + 64]), bytes(64))          # wiped
        self.assertEqual(s.m[NET_CFG], 0)
        print('\nsetup: worst frame %d cycles' % s.worst)
        self.assertLess(s.worst, 22000)
        hellos = [p for svc, op, p in line.requests if svc == 0 and op == 0]
        self.assertTrue(any(p.endswith(bytes([7, 6, 1])) for p in hellos), hellos)

    def test_wrong_password(self):
        line = Stick()
        s = Setup(line, [A, DOWN, A, B], ['nope', ''])
        s.run()
        self.assertEqual(line.wifi, 4)
        self.assertTrue(any('failed: password' in r for r in s.shots[-1]), s.shots[-1])

    def test_open_network_by_name(self):
        line = Stick()
        line.nets[0] = (b'Cafe', 200, 0, 6)
        s = Setup(line, [DOWN, A, B], ['Cafe', ''])
        s.run()
        net = [(op, p) for svc, op, p in line.ops if svc == 1]
        self.assertIn((4, b'\x00Cafe'), net)
        self.assertEqual([p for op, p in net if op == 5], [b'\x00'])   # one empty piece
        self.assertEqual([p for op, p in net if op == 6], [bytes([4, 0])])

    def test_long_name_and_password_in_pieces(self):
        line = Stick()
        name = 'N' * 27
        s = Setup(line, [DOWN, A, B], [name, 'p' * 27, 'q' * 27, 'r' * 27, ''])
        s.run()
        self.assertEqual(line.name, name.encode())
        self.assertEqual(line.password, (b'p' * 27 + b'q' * 27 + b'r' * 27)[:63])
        self.assertEqual([p for svc, op, p in line.ops if op == 6 and svc == 1], [bytes([27, 63])])

    def test_pair_a_keyboard(self):
        line = Stick()
        s = Setup(line, [DOWN, DOWN, DOWN, A, A, B], [])
        s.run()
        kbd = [(op, p) for svc, op, p in line.ops if svc == 6]
        self.assertEqual([p for op, p in kbd if op == 4], [b'\x00'])  # PAIR 0, once
        self.assertEqual(len([1 for op, p in kbd if op == 2]), 2)      # BUSY, then started
        self.assertTrue(seen(s.shots, 'Keychron K3'))
        self.assertTrue(any('connected' in r for r in s.shots[-1]), s.shots[-1])

    def test_forget(self):
        line = Stick()
        line.wifi, line.joined, line.name = 3, b'HomeNet', b'HomeNet'
        s = Setup(line, [DOWN, DOWN, A, A, B], [])
        s.run()
        self.assertEqual([op for svc, op, p in line.ops if svc == 1].count(7), 1)
        self.assertTrue(any('not set up' in r for r in s.shots[-1]), s.shots[-1])

    def test_forget_no(self):
        line = Stick()
        line.wifi, line.joined, line.name = 3, b'HomeNet', b'HomeNet'
        s = Setup(line, [DOWN, DOWN, A, B, B], [])
        s.run()
        self.assertNotIn(7, [op for svc, op, p in line.ops if svc == 1])

    def test_no_nesp32(self):
        line = Stick(present=False)
        s = Setup(line, [A, B], [])
        s.run()
        self.assertTrue(seen(s.shots, 'no nesp32 answers'))
        self.assertEqual(line.ops, [])
        self.assertEqual(s.m[NET_CFG], 0)


if __name__ == '__main__':
    unittest.main(verbosity=2)
