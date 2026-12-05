#!/usr/bin/env python3
"""Check the XSP driver (src/xs.s): the console's side of XS-1's protocol.

Runs xs.s's routines on py65 (bank 4 at $8000, bank 7 at $C000) against a
model of XS-1 on the tape jacks.  The model reads every change of $4016
bit 0 (OUT0, the SAVE jack) with its CPU cycle, decodes the console's up
packets the way XS-1's firmware does (it learns B and D from the training,
and the clock from the preamble), answers as the speed-test firmware does
(HELLO, PATTERN, ECHO, TIME, SETPROFILE), and plays its down packet back on
$4016 bit 1 (the LOAD jack) at exact cycles, with the reader's input
switched on only while $4016 bit 2 is set.

The spec is hardware/external-storage/README.md on the repo's
hardware/external-storage branch; the firmware's own XSP code is xsp.c
there.  This model is written from the spec, not from that code.
"""
import os
import random
import re
import sys
from bisect import bisect_right
from py65.devices.mpu6502 import MPU

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mmc1_boot import MMC1Bus, ROM, LBL  # noqa: E402

STOP = 0x0300
CPU_HZ = 1789773
XBUF = 0x0420
XQ = 0x0630
P, SYNC = 200, 600
PROFILES = {0: (128, 48, 68), 1: (96, 32, 40)}


def labels():
    out = {}
    for line in open(LBL):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out


def crc16(data, crc=0xFFFF):
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def pattern(seed, n):
    return bytes((seed + 37 * i + (i >> 8)) & 0xFF for i in range(n))


def down_halves(prof, seq, payload, pre=32):
    """A down packet as half-cycle lengths (CPU cycles)."""
    b, e, d = prof
    n = len(payload)
    hdr = [0x58, 0x52, seq, n & 0xFF, n >> 8]
    hdr.append((sum(hdr) + 0xA5) & 0xFF)
    crc = crc16(bytes(hdr) + payload)
    out = [P] * pre + [SYNC, P]

    def byte(x):
        for i in range(4):
            out.append(b + (e if i == 0 else 0) + ((x >> (6 - 2 * i)) & 3) * d)
    for x in hdr:
        byte(x)
    out += [P] * 4
    for x in payload + bytes([crc >> 8, crc & 0xFF]):
        byte(x)
    out += [P] * 2
    return out


class UpDecoder:
    """XS-1's reader for up packets: fed half cycles in CPU cycles."""

    def __init__(self):
        self.reset()
        self.halves = []            # every data half, with its symbol, for checks

    def reset(self):
        self.state, self.run, self.sum = 'hunt', 0, 0.0

    def feed(self, h):
        if self.state == 'hunt':
            avg = self.sum / self.run if self.run else 0
            if 150 <= h <= 260 and (not self.run or abs(h - avg) <= 0.15 * avg):
                self.run += 1
                self.sum += h
                self.avg = self.sum / self.run
                return None
            if self.run >= 12 and 2.2 * avg <= h <= 3.8 * avg:
                self.state, self.preamble = 'guard', avg
                return None
            self.run, self.sum = (1, h) if 150 <= h <= 260 else (0, 0.0)
            return None
        if self.state == 'guard':
            if not 0.5 * P <= h <= 1.6 * P:
                self.reset()
                return None
            self.state, self.tr = 'train', []
            return None
        if self.state == 'train':
            self.tr.append(h)
            if len(self.tr) == 8:
                self.b = sum(self.tr[:4]) / 4
                self.d = (sum(self.tr[4:]) / 4 - self.b) / 3
                self.state, self.bytes, self.sym, self.need = 'data', [], [], 6
            return None
        if self.state == 'gap':
            if not 0.5 * P <= h <= 1.6 * P:
                self.reset()
                return None
            self.gap += 1
            if self.gap == 4:
                self.state, self.need = 'data', 6 + self.len + 2
            return None
        x = (h - self.b) / self.d
        k = round(x)
        if k < 0 or k > 3 or abs(x - k) > 0.4:
            self.reset()
            return None
        self.halves.append((h, k))
        self.sym.append(k)
        if len(self.sym) == 4:
            s = self.sym
            self.bytes.append(s[0] << 6 | s[1] << 4 | s[2] << 2 | s[3])
            self.sym = []
            if len(self.bytes) == self.need:
                if self.need == 6:
                    h_ = self.bytes
                    self.len = h_[3] | h_[4] << 8
                    if h_[0] != 0x58 or h_[1] != 0x51 or h_[5] != (sum(h_[:5]) + 0xA5) & 0xFF:
                        self.reset()
                        return None
                    self.state, self.gap = 'gap', 0
                    return None
                data = bytes(self.bytes)
                self.reset()
                body = data[:6 + self.len]
                if crc16(body) != (data[-2] << 8 | data[-1]):
                    return 'crc'
                return data
        return None


class XS1:
    """The speed-test firmware, as far as the console can tell."""

    def __init__(self, bus):
        self.bus = bus
        self.dec = UpDecoder()
        self.prof = PROFILES[0]
        self.last = None            # (seq, reply halves) for a resend
        self.drop = 0               # replies to lose on purpose
        self.requests = []
        self.jitter = 0
        self.rnd = random.Random(1)
        self.lag = 360              # 0.2 ms after the request's end

    def edge(self, cycle, half):
        got = self.dec.feed(half)
        if got is None or got == 'crc':
            return
        seq, payload = got[2], got[6:-2]
        self.requests.append(payload)
        if self.last and self.last[0] == seq:
            halves = self.last[1]
        else:
            halves = self.answer(seq, payload)
            self.last = (seq, halves)
        if self.drop:
            self.drop -= 1
            return
        self.bus.play_at(cycle + self.lag, halves, self.jitter, self.rnd)

    def answer(self, seq, p):
        cmd, prof = p[0], self.prof
        rep = bytes([0])
        if cmd == 0x01:                             # HELLO
            mask = p[2] if len(p) > 2 else 1
            best = 1 if mask & 2 else 0
            rep += bytes([1, 0, 1, 0, 0, 0, 0, best])
            prof = PROFILES[0]
            self.prof = PROFILES[best]
        elif cmd == 0x41:                           # PATTERN
            n = p[2] | p[3] << 8
            rep += pattern(p[1], n)
        elif cmd == 0x40:                           # ECHO
            rep += p[1:]
        elif cmd == 0x45:                           # TIME, in us
            us = int(self.bus.mpu.processorCycles * 1e6 / CPU_HZ)
            rep += us.to_bytes(4, 'little')
        elif cmd == 0x43:                           # SETPROFILE
            self.prof = (p[1] | p[2] << 8, p[3] | p[4] << 8, p[5] | p[6] << 8)
        else:
            rep = bytes([1])                        # NOCARD
        return down_halves(prof, seq, rep)


class XSBus(MMC1Bus):
    def __init__(self, prg):
        super().__init__(prg, 0x0C, 4)              # bank 4 at $8000, 7 at $C000
        self.mpu = None
        self.xs = XS1(self)
        self.last = 0x01
        self.edges = []             # LOAD: absolute cycles of its edges
        self.level0 = 0
        self.out_last = None        # (cycle, level) of OUT0's last change
        self.bit2_off = 0           # writes with bit 2 clear while playing

    def play_at(self, start, halves, jitter, rnd):
        t = start
        new = []
        for h in halves:
            new.append(t + (rnd.randint(-jitter, jitter) if jitter else 0))
            t += h
        new.append(t)
        # keep what has already played; the rest is replaced
        now = self.mpu.processorCycles
        self.edges = [e for e in self.edges if e <= now] + [e for e in new if e > now]
        if len(self.edges) % 2 != len([e for e in self.edges if e <= now]) % 2:
            pass

    def __getitem__(self, addr):
        if addr == 0x4016:
            v = 0
            if self.last & 0x04:
                n = bisect_right(self.edges, self.mpu.processorCycles)
                v |= ((self.level0 ^ n) & 1) << 1
            return v
        if addr == 0x4017:
            return 0
        return super().__getitem__(addr)

    def __setitem__(self, addr, value):
        if addr == 0x4016:
            if not value & 0x04:
                self.bit2_off += 1
            now = self.mpu.processorCycles
            lvl = value & 1
            if self.out_last is None:
                self.out_last = (now, lvl)
            elif lvl != self.out_last[1]:
                self.xs.edge(now, now - self.out_last[0])
                self.out_last = (now, lvl)
            self.last = value
            return
        super().__setitem__(addr, value)


def call(bus, mpu, addr, limit=200_000_000):
    mpu.memory[0x1FF] = (STOP - 1) >> 8
    mpu.memory[0x1FE] = (STOP - 1) & 0xFF
    mpu.sp = 0xFD
    mpu.pc = addr
    start = mpu.processorCycles
    while mpu.pc != STOP:
        mpu.step()
        assert mpu.processorCycles - start < limit, 'runaway at %04X' % mpu.pc


class Console:
    def __init__(self, prg, lbl):
        self.bus = XSBus(prg)
        self.mpu = MPU(memory=self.bus)
        self.bus.mpu = self.mpu
        self.lbl = lbl
        self.call('xs_defaults')
        self.bus[0x4016] = 0x05                     # what xs_on leaves
        self.bus[lbl['tout']] = 0x05
        self.bus[0xFC] = 0                          # tlev
        self.call('xs_tables')

    def call(self, name):
        call(self.bus, self.mpu, self.lbl[name])
        return not (self.mpu.p & 1)

    def w(self, addr, *vals):
        for i, v in enumerate(vals):
            self.bus[addr + i] = v

    def r(self, addr, n):
        return bytes(self.bus[addr + i] for i in range(n))

    def ask(self, cmd, args=b'', pat=0, seed=0):
        self.w(XQ, cmd, *args)
        self.w(XQ + 24, len(args), pat & 0xFF, pat >> 8, seed)
        ok = self.call('xs_ask')
        n = self.bus[0xE0] | self.bus[0xE1] << 8
        return ok, self.r(XBUF + 6, n)

    def set_down(self, prof):
        b, e, d = prof
        self.w(self.lbl['xs_B'], b, e, d)
        self.call('xs_tables')

    def set_up(self, n0, dn):
        self.w(self.lbl['xs_un0'], n0, dn)


def main():
    lbl = labels()
    # labels for WRAM and zero page come from nesos.inc, not the label file
    inc = open(os.path.join(os.path.dirname(ROM), '..', 'src', 'nesos.inc')).read()
    def const(name):
        return int(re.search(r'^%s\s*=\s*(\$[0-9A-F]+|\d+)' % name, inc, re.M).group(1)
                   .replace('$', '0x'), 0)
    xsw = const('SCRIPTBUF') + const('SCRIPTMAX')       # XSW (build 16: $7FB0)
    lbl.update({'xs_B': xsw + 2, 'xs_un0': xsw + 6, 'xs_seq': xsw + 1,
                'xc_again': xsw + 14, 'tout': 0xE8})
    prg = open(ROM, 'rb').read()[16:]
    failures = []

    def check(what, got, want=True):
        ok = got == want
        print('%-48s %s' % (what, 'ok' if ok else 'FAIL %r' % (got,)))
        if not ok:
            failures.append(what)

    # HELLO: answered in profile 0, then profile 1
    c = Console(prg, lbl)
    ok, rep = c.ask(0x01, bytes([1, 3]))
    check('HELLO answered', (ok, rep[0], rep[8]), (True, 0, 1))

    # PATTERN: 512 bytes down, both profiles, many start phases
    for prof in (0, 1):
        good = 0
        for i in range(12):
            c = Console(prg, lbl)
            c.set_down(PROFILES[prof])
            c.bus.xs.prof = PROFILES[prof]
            c.bus.xs.lag = 360 + i * 3              # every phase of the 16-cycle loop
            ok, rep = c.ask(0x41, bytes([i, 0, 2]))
            good += ok and rep == bytes([0]) + pattern(i, 512)
        check('PATTERN 512 down, profile %d, 12 phases' % prof, good, 12)

    # the console's own check of the pattern (xs_pat_ok)
    c = Console(prg, lbl)
    ok, rep = c.ask(0x41, bytes([77, 0, 2]))
    c.mpu.a = 77
    c.call('xs_pat_ok')
    check('xs_pat_ok on a good block', bool(c.mpu.p & 2), True)
    c.bus[XBUF + 7 + 300] ^= 1
    c.mpu.a = 77
    c.call('xs_pat_ok')
    check('xs_pat_ok on a damaged block', bool(c.mpu.p & 2), False)

    # ECHO: 512 bytes up and back, at two up timings
    for n0, dn, name in ((19, 14, 'B 128 D 70'), (13, 8, 'B 98 D 40')):
        c = Console(prg, lbl)
        c.set_up(n0, dn)
        ok, rep = c.ask(0x40, b'', pat=512, seed=9)
        check('ECHO 512 up and down, up %s' % name, ok and rep == bytes([0]) + pattern(9, 512))
        # every data half the console sent is exactly B + kD
        b, d = 5 * n0 + 33, 5 * dn
        bad = [(h, k) for h, k in c.bus.xs.dec.halves if h != b + k * d]
        check('  every up half exactly B + kD (%d halves)' % len(c.bus.xs.dec.halves), bad, [])
        check('  learned clock from the preamble', abs(c.bus.xs.dec.preamble - P) < 0.5)

    # a lost reply: sent again with the same sequence number, answered once
    c = Console(prg, lbl)
    c.bus.xs.drop = 1
    seq = c.bus[lbl['xs_seq']]
    ok, rep = c.ask(0x41, bytes([5, 0, 2]))
    check('reply lost once: asked again, then good', ok and rep[1:] == pattern(5, 512))
    check('  the same request twice', len(c.bus.xs.requests), 2)
    check('  sequence number moves on by one', c.bus[lbl['xs_seq']], (seq + 1) & 0xFF)
    check('  counted as sent again', c.bus[lbl['xc_again']] >= 1)

    # no XS-1: three tries, then C set
    c = Console(prg, lbl)
    c.bus.xs.drop = 99
    ok, _ = c.ask(0x01, bytes([1, 3]))
    check('no reply at all: gives up after 3 tries', (ok, len(c.bus.xs.requests)), (False, 3))

    # wobble on XS-1's edges (its edges are exact; this is margin)
    for prof, jit in ((0, 4), (0, 8), (1, 2)):
        good = 0
        for i in range(8):
            c = Console(prg, lbl)
            c.set_down(PROFILES[prof])
            c.bus.xs.prof = PROFILES[prof]
            c.bus.xs.jitter = jit
            c.bus.xs.rnd = random.Random(i)
            ok, rep = c.ask(0x41, bytes([i, 0, 2]))
            good += ok and rep[1:] == pattern(i, 512)
        print('  (margin) profile %d, +-%d cycles on every edge: %d/8' % (prof, jit, good))
        if (prof, jit) == (0, 4):
            check('profile 0 with +-4 cycles of wobble', good, 8)

    # SETPROFILE: the reply comes in the old timing, the next in the new
    c = Console(prg, lbl)
    ok, rep = c.ask(0x43, bytes([110, 0, 40, 0, 50, 0]))
    c.set_down((110, 40, 50))
    ok2, rep2 = c.ask(0x41, bytes([3, 0, 2]))
    check('SETPROFILE, then PATTERN in the new timing', (ok, ok2 and rep2[1:] == pattern(3, 512)),
          (True, True))

    # the recorder input stays on: no $4016 write clears bit 2
    check('$4016 bit 2 never cleared in a session', c.bus.bit2_off, 0)

    if failures:
        print('FAILED:', ', '.join(failures))
        return 1
    print('all passed')
    return 0


if __name__ == '__main__':
    sys.exit(main())
